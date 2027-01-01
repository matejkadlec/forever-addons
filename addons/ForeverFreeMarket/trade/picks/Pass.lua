local _, FM = ...

-- The candidates of a pass and why an item is none (Candidates, FM.PicksCampRows), and one candidate judged as a pick
-- (EvaluateKind, Evaluate)
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_format = string.format
local table_concat = table.concat

local AH_CUT, COUNT, LISTING_HOURS, TARGET, WAIT_TABLE = PP.AH_CUT, PP.COUNT, PP.LISTING_HOURS, PP.TARGET, PP.WAIT_TABLE
local LEARN_DAYS, EMPTY, M, Name, Count, GREY = PP.LEARN_DAYS, PP.EMPTY, PP.M, PP.Name, PP.Count, PP.GREY
local Earns, UnderProfit, Ladder, Yours, Deposit8 = PP.Earns, PP.UnderProfit, PP.Ladder, PP.Yours, PP.Deposit8
local Demand, HeldOf, StockWhere = PP.Demand, PP.HeldOf, PP.StockWhere
local PlanCraft = PP.PlanCraft
local Purchases, NoGold, WaitInfo = PP.Purchases, PP.NoGold, PP.WaitInfo
local EvaluateCraft, EvaluateVendor = PP.EvaluateCraft, PP.EvaluateVendor
local Clock, BoughtSince, EvaluateFlip = PP.Clock, PP.BoughtSince, PP.EvaluateFlip

---------------------------------------------------------------- the pass

-- Why a way to learn a recipe is beyond the Picks filters' limits: "needs level 45, you are 43 (Over character
-- level is off)", "needs skill 300, you have 280 (Over skill level cap is 10)"; another character's recipe (FRV-12,
-- who = its name) at its skill and level: "Bankalt has 280", "Bankalt is 43"
local function LimitReason(e, skill, level, who)
    local F = PP.P.filters
    local maxSkill, maxLevel = FM.RecipeLimits(F, skill, level)
    local bits = {}
    if e.req > maxSkill then
        bits[#bits + 1] = string_format("needs skill %d, %s %d (%s)", e.req, who and (who .. " has") or "you have", skill,
            F.overSkill and string_format("Over skill level cap is %d", F.overSkillCap) or "Over skill level is off")
    end
    if e.level > maxLevel then
        bits[#bits + 1] = string_format("needs level %d%s, %s %d (%s)", e.level, e.rankLevel and " for " .. e.rank or "", who and (who .. " is") or "you are", level or 0,
            F.overLevel and string_format("Over character level cap is %d", F.overLevelCap) or "Over character level is off")
    end
    return table_concat(bits, "; ")
end

-- The cheapest way to learn a recipe with a known price and a known skill requirement, a trainer or vendor being the nearest
-- of its kind (FM.LearnWays, FRV-1321): one you can learn now
-- ("learn": your skill and your character level reach it), else one within the Picks filters' "Over skill level" and
-- "Over character level" caps ("level": information only, FRV-89, FRV-91; an unknown level counts as none). A way
-- that asks for a reputation you do not have (FRV-325) is taken only when no other way fits and "Over reputation
-- level" is checked (unchecked by default: "needs Honored with Timbermaw Hold (you are Friendly)"), so a recipe that
-- another vendor or a pattern on the AH teaches without it is learned there. The skill and level are those of the
-- recipe's character (FRV-12: another character's as ForeverArtisan and its last login saved them). A vendor paid in
-- items counts at their price on the market (FRV-533, row.learnPrices); one paid in something without a price
-- (Merchant's Favor) and a pattern that only drops (FRV-535) are no way to plan with, the reason names them. A recipe over
-- the cap of its character's rank (craft.later, FRV-1335) needs the level of the ranks up to it too: "level" at best.
-- Returns it, or nil and why none fits
local function Learnable(row)
    local skill = tonumber(row.craft.skillNow) or 0
    -- another character's level as last saved, nil when not known (no limit then, as on Craft and Learn)
    local level = PP.P.level
    if row.craft.other then level = row.craft.charLevel end
    local maxSkill, maxLevel = FM.RecipeLimits(PP.P.filters, skill, level)
    local now, later, blocked, lockedNow, lockedLater, unpriced
    for _, route in ipairs(FM.PicksLearnWays(row.craft, not row.craft.later)) do
        local price = FM.LearnRoutePrice(row, route)
        if route.kind == "ah" then
            local ladder = Ladder(route.key)
            price = ladder[1] and ladder[1][1]
        end
        if not price and (route.costs or route.kind == "drop") then unpriced = unpriced or route end
        if price and route.req and not route.est then
            local rank, rankLevel = nil, nil
            if row.craft.later and FM.RankFor then rank, rankLevel = FM.RankFor(row.craft.profName, row.craft.skillCap, route.req) end
            local own = route.level or 0
            local e = { price = price, req = route.req, level = math_max(own, rankLevel or 0),
                rank = rank, rankLevel = (rankLevel or 0) > own or nil, ah = route.kind == "ah",
                pattern = route.kind == "ah" and route.key or nil,
                where = route.kind == "ah" and "pattern on the AH" or (route.where or "?"),
                repNeed = FM.RouteRepLocked and FM.RouteRepLocked(row.craft, route) or nil,
                barter = route.kind == "vendor" and route.barter or nil, -- your Bartering on its price (FRV-477)
                -- the items it is paid in (FRV-533)
                costs = route.costs, paidIn = route.costs and FM.RouteCostsText(route) or nil,
                route = route } -- where its character goes for it (FRV-622, FM.SortCrafters)
            if e.req <= skill and (not level or e.level <= level) then
                if e.repNeed then
                    if not lockedNow or price < lockedNow.price then lockedNow = e end
                elseif not now or price < now.price then
                    now = e
                end
            elseif e.req <= maxSkill and e.level <= maxLevel then
                if e.repNeed then
                    if not lockedLater or price < lockedLater.price then lockedLater = e end
                elseif not later or price < later.price then
                    later = e
                end
            elseif not blocked or e.req + e.level < blocked.req + blocked.level then
                blocked = e -- the nearest one names the limit
            end
        end
    end
    local best = now or later
    if not best and PP.P.filters.overRep then best = lockedNow or lockedLater end
    if not best then
        local locked = lockedNow or lockedLater
        if locked then return nil, "needs " .. FM.RepNeedText(locked.repNeed) end
        if blocked then return nil, LimitReason(blocked, skill, level, FM.CraftOtherChar(row.craft)) end
        if unpriced then return nil, FM.UnpricedRouteText(row.craft, unpriced) end
        return nil, "recipe price or skill requirement not known yet"
    end
    best.skill, best.charLevel = skill, level
    best.kind = (best == now or best == lockedNow) and "learn" or "level"
    return best
end

-- The Blueprint of a crafting station you lack (FRV-454), for Tools and Candidates: only with "Include not learned
-- crafting stations" checked; the Camping recipe of the craft's character that makes the station (P.campRows), not
-- learned, its materials priced, and one you can learn now (Learnable: your skill, character level and reputation, the
-- skill rules of FRV-362 on the Blueprint's own requirement; one only within the caps is none). Returns { price, mats,
-- cost, learn, row, name }: the Blueprint's price, one station's materials, the charge a pick pays (the Blueprint over
-- LEARN_DAYS, as a recipe to learn, and the materials), the way to learn it, its row and the station's name; else nil.
-- A function of FM, not a local: the one file's main chunk was at Lua 5.1's 200 locals until FRV-1069
function FM.PicksBlueprintOf(s, craft)
    if not (PP.P.filters and PP.P.filters.stations) then return nil end
    local row = FM.PicksCampRow(s, craft)
    if not row or row.learned or row.missing or not row.cost then return nil end
    local l = Learnable(row)
    if not (l and l.kind == "learn") then return nil end
    local mats = row.cost / FM.CraftYield(row.craft)
    return { price = l.price, mats = mats, cost = l.price / LEARN_DAYS + mats, learn = l, row = row, name = s.name }
end

-- What a crafting station you have none of costs a pick (FRV-740): the cheaper of one on the AH and, when the craft's
-- character learned its Blueprint, the materials of its recipe. Returns the price, "buy" or "craft" and the AH's price
-- (nil: none there); nil when neither has a price. One whose Blueprint you could still learn is FM.PicksBlueprintOf's
function FM.PicksStationPrice(s, craft)
    local level = s.key and Ladder(s.key)[1]
    local top = level and level[1] or nil
    local row = s.learned and FM.PicksCampRow(s, craft)
    local mats = row and row.learned and not row.missing and row.cost or nil
    if mats and (not top or mats < top) then return mats, "craft", top end
    if top then return top, "buy", top end
    return nil
end

-- The row of the Camping recipe that makes a station, of the craft's character (P.campRows), or nil
function FM.PicksCampRow(s, craft)
    if not (PP.P.campRows and type(s) == "table" and type(craft) == "table") then return nil end
    return PP.P.campRows[tostring(craft.char) .. "|" .. tostring(s.key)]
end

-- The Camping recipes, learned or not, by character and station (P.campRows, FM.PicksCampRow's table), from
-- the pass's crafts (out.crafts). Every pass that judges a craft builds it (FRV-463): Candidates for the plan,
-- FM.RemakePick for an edited pick out of scope and FM.PreviewPick for "Add item to Picks...", so these take a
-- station's Blueprint or recipe as the plan does. A function of FM, not a local: the main chunk was at Lua 5.1's 200
-- locals until FRV-1069
function FM.PicksCampRows(out)
    PP.P.campRows = {}
    FM.EachCrafterRow(type(out) == "table" and out.crafts or EMPTY, function(row)
        if row.craft.camping then PP.P.campRows[tostring(row.craft.char) .. "|" .. row.key] = row end
    end)
end

-- "Exclude already listed items" (FRV-89; four thresholds since 1.107, FRV-389): your listings of the item (all your
-- characters, as the room on the AH counts them, Yours) reach the thresholds in use (P.listedOn: its box in the Picks
-- filters, FRV-587): every one, or with "At least one must apply" (P.listedOn.any, FRV-1087) one of them. They are units (an
-- item that stacks has a number of its own when one is set, listedCountStack, FRV-1122), their value at your listing prices, a
-- share of the row's C/8h and of its C/24h (the table's own
-- numbers, sold12 x 8 / 12 and sold12 x 2, not rounded: X% of C/24h is 3X% of C/8h). A share threshold of a row whose
-- circulation is not known (no sold12) is not reached: the room refuses the item then, with its own reason; with C = 0
-- any listing reaches it (listed x 100 >= X x C, no division). No threshold in use: any listing. A threshold not in use
-- is ignored whatever its stored value. Returns why, naming the item's numbers and the thresholds that left it out, or nil
local function ListedOut(row)
    local F, on = PP.P.filters, PP.P.listedOn
    if not F.noListed then return nil end
    local n = Yours(row.key)
    if n <= 0 then return nil end
    -- the item's numbers and the thresholds it reached
    local bits, from, used, reached = { string_format("you list %s already", Count(n)) }, {}, 0, 0
    local function Threshold(met, bit, name)
        used = used + 1
        if not met then return end
        reached = reached + 1
        if bit then bits[#bits + 1] = bit end
        if name then from[#from + 1] = name end
    end
    -- a count of 1 and a value of 1c are reached by any listing: named only where one threshold is enough
    if on.count then
        local stacks = F.listedCountStack > 0 and Demand(row.key).commodity
        local least = stacks and F.listedCountStack or F.listedCount
        Threshold(n >= least, nil, (on.any or least > 1) and string_format("%s %s%s", FM.FormatCount(least),
            least == 1 and "unit" or "units", stacks and " of an item that stacks" or ""))
    end
    if on.value then
        -- the value of the units still counted: the average of what you listed them at; the lowest threshold (1c) holds
        -- for any listing, also one whose price is not known (a bid only auction no post tells about)
        local e, least = PP.P.listings[row.key], F.listedValue
        local value = (e and e.value and e.n > 0) and e.value * n / e.n or 0
        Threshold(least <= 1 or value >= least, least > 1 and "worth " .. M(value), (on.any or least > 1) and M(least) .. " worth")
    end
    local sold12 = type(row.sold12) == "number" and row.sold12 or nil
    local function Share(pct, hours, name)
        local circ = sold12 and sold12 * hours / 12
        -- reached at exactly X% too (the small term: C/8h = sold12 x 8 / 12 is seldom exact in floating point)
        if not circ or n * 100 < pct * circ - 1e-6 then return Threshold(false) end
        -- reached, so at least the threshold's whole percent (the small term keeps 15.0 from showing as 14%)
        Threshold(true, circ <= 0 and string_format("its %s is 0", name)
            or string_format("%d%% of its %s", math_floor(n * 100 / circ + 1e-6), name), string_format("%d%% of %s", pct, name))
    end
    if on.share8 then Share(F.listedShare8, 8, "C/8h") end
    if on.share24 then Share(F.listedShare24, 24, "C/24h") end
    if on.any and used > 0 and reached == 0 or not on.any and reached < used then return nil end
    return string_format("%s (Exclude already listed items%s)", table_concat(bits, ", "),
        from[1] and (": from " .. table_concat(from, on.any and " or " or " and ")) or "")
end

-- A craft or a recipe to learn (FRV-748) whose price now is at most 95% of the usual one, which has a price on all 7 days
-- (FRV-781), and that would earn your minimum profit per item (FRV-126) listed at 95% of the usual price: a wait may make
-- it a pick although it earns too little now (WaitInfo says whether it does)
local function MayWait(row)
    if not (row.usual and row.sell and row.cost) or not FM.UsualFullWeek(row)
        or (row.capped or row.sell) > WAIT_TABLE.SHALLOW * row.usual then
        return false
    end
    local unit = row.cost / FM.CraftYield(row.craft) -- per unit at the average yield (FRV-412)
    return Earns(math_floor(TARGET * row.usual) * (1 - AH_CUT) - unit, unit)
end

-- A craft row of the table earns too little for a pick now: no known profit, or under the Profit of the Picks row
-- (FRV-126). Its size is not known yet, so the amount per pick (FRV-635) leaves out only one that earns nothing; the
-- evaluator checks the pick's total once it is sized
local function TooLittle(row)
    local makes = FM.CraftYield(row.craft) -- per unit at the average yield (FRV-412)
    return not row.profit or not Earns(row.profit / makes, row.cost / makes)
end

-- Why a recipe is under the Skill up of Picks' filters (FRV-291): "green at your skill 250 (Skill up: Yellow and up)"
local function SkillUpWhy(craft)
    local level, skill = FM.SkillUpLevel(craft)
    local want = PP.P.filters.skillUp or 0
    local option = string_format("Skill up: %s%s", FM.SKILL_UP_NAMES[want] or "?", want < 3 and " and up" or "")
    -- another character's recipe (FRV-12): "at Bankalt's skill 250"
    local whose = FM.CraftOtherChar(craft)
    whose = whose and (whose .. "'s") or "your"
    if level == FM.SKILL_UP_RED then -- by the color it has once it can be learned (FRV-1335)
        return string_format("%s as soon as it can be learned, not learnable at %s skill %d yet (%s)",
            string.lower(FM.SKILL_UP_NAMES[FM.SkillUpWhenLearned(craft)] or "?"), whose, skill or 0, option)
    end
    if not level then return string_format("its skill-up color is not known (%s)", option) end
    -- the highest skill (FRV-380): no recipe gives a skill-up any more
    if skill and skill >= FM.PROFESSION_MAX_SKILL then
        return string_format("no more skill-ups at %s skill %d, the max (%s)", whose, skill, option)
    end
    return string_format("%s at %s skill %d (%s)", string.lower(FM.SKILL_UP_NAMES[level] or "?"), whose, skill or 0, option)
end

-- Whether a recipe to level for shows only since FRV-1335: over the cap of its character's rank, or not learnable yet with a
-- Skill up chosen. It is a candidate only where the product has no other, so the plan stays what it was without it
local function OnlyInfo(row)
    if row.craft.later then return true end
    return (PP.P.filters.skillUp or 0) > 0 and row.learned == false and FM.SkillUpLevel(row.craft) == FM.SKILL_UP_RED
end

-- Break: called between two rows by a plan, which goes on in the next frame there (FM.PlanBreak, FRV-570). only: the items
-- to make candidates for, { [key] = true } (a light pass, FRV-768), nil: every row's
local function Candidates(out, why, Break, only)
    Break = Break or function() end
    local function Rows(rows)
        if not only then return rows or EMPTY end
        local mine = {}
        for _, row in ipairs(rows or EMPTY) do
            if only[row.key] then mine[#mine + 1] = row end
        end
        return mine
    end
    local list = {}
    local OUT_OF_SCOPE = "a recipe of another of your characters (Character)"
    -- Picks' Rarities (FRV-278): an item of an unchecked quality is no candidate (the crafted, resold or listed item;
    -- materials of any quality are still bought). A pick you set stays (SetCandidate, whatever the filters say)
    local function RarityOut(key)
        local hidden, quality = FM.TableRarityHidden("picks", key)
        if hidden then why[key] = string_format("%s items are hidden (Rarities)", FM.RarityName(quality)) end
        return hidden
    end
    -- whether a crafting station is on the AH (FRV-407): the plan can buy it, whatever Include not learned crafting
    -- stations says
    local function OnAH(s)
        return s.key ~= nil and Ladder(s.key)[1] ~= nil
    end
    -- the first station the plan buys for a recipe (FRV-407): you lack it, your skill can place it, one is on the AH; or
    -- you learned its Blueprint and have none, and one can be bought or crafted (FRV-740)
    local function BuyStation(craft)
        for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft, nil, not PP.P.ownStock) or EMPTY) do
            if not s.have and s.gap == 0 and OnAH(s) then return s end
            if s.learned and s.own <= 0 and not s.placed and FM.PicksStationPrice(s, craft) then return s end
        end
        return nil
    end
    -- the Camping recipes, by character and station (FRV-454: FM.PicksBlueprintOf, FRV-740: FM.PicksStationPrice)
    FM.PicksCampRows(out)
    -- every station a recipe lacks with none on the AH comes from its Blueprint (FRV-454): then the plan may learn it
    -- and craft the station (Tools), so the recipe is no information only (FRV-407) but a candidate; EvaluateCraft
    -- says when the Blueprint does not pay off with it
    local function BlueprintsCover(craft)
        local any = false
        for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft, nil, not PP.P.ownStock) or EMPTY) do
            if not s.have and s.gap == 0 and not OnAH(s) then
                if not FM.PicksBlueprintOf(s, craft) then return false end
                any = true
            end
        end
        return any
    end
    -- Who lists units of a craft's item that nothing is crafted of (a Stock pick): the character judged, else with "All
    -- characters" the logged-in one; nil when neither holds any (FRV-622)
    local function Holder(row, foreign)
        local own = foreign and PP.P.char or (row.craft.other and row.craft.char) or PP.P.me
        for k = 1, 2 do
            if k == 2 and PP.P.char ~= FM.CHAR_ALL then break end
            local who = k == 1 and own or PP.P.me
            FM.PicksHolder(who)
            if HeldOf(row.key) > 0 then return who end
        end
        return nil
    end
    -- A learned craft that earns too little at the AH's material prices while you hold all the materials of at least one
    -- craft of it (FRV-782): kept for a second look that counts them at what they bring sold back (EvaluateKind), when the
    -- filters let it be crafted. Returns why it is no pick at the AH's prices (the reason when the look finds nothing held
    -- any more), or nil: then it is judged as without them, a carried pick with nothing held too
    local function HeldLook(row, foreign, stationsOk)
        local craft = row.craft
        if not row.learned or foreign or PP.P.noStock or PP.P.filters.noCraft or not stationsOk or not FM.CraftInProf(craft, PP.P.prof)
            or ((PP.P.filters.skillUp or 0) > 0 and not FM.SkillUpPasses(craft, PP.P.filters.skillUp)) then
            return nil
        end
        FM.PicksHolder(craft.other and craft.char or nil)
        PP.P.heldOnly = true
        local ok, plan = pcall(PlanCraft, row, math.huge, craft.makes or 1, nil, true, 0, 0)
        PP.P.heldOnly = nil
        if not ok then error(plan, 0) end
        if plan.runs < 1 then return nil end
        local makes = FM.CraftYield(craft)
        return UnderProfit((row.profit or 0) / makes, row.cost / makes)
    end
    -- One character's craft or recipe judged by Picks' filters at its own skill, level and reputation: its candidate, or
    -- nil and why. foreign: none of the characters that count has the recipe (the character dropdown, FRV-622): only
    -- units of its item the character chosen holds, a Stock pick
    local function Judge(row, foreign)
        local listedWhy = ListedOut(row)
        local holder = Holder(row, foreign)
        local heldLook -- (FRV-782) the craft earns too little, but you hold its materials
        -- its crafting stations (FRV-362): whether the Picks filters let them count (else why not), the first one over
        -- your skill that they let count, and (FRV-407) the first you lack with none on the AH that they let count; one
        -- on the AH counts whatever they say
        local stationsOk, stationWhy, stationOver, stationNone = true, nil, nil, nil
        if FM.StationsPass then
            stationsOk, stationWhy, stationOver, stationNone = FM.StationsPass(row.craft, PP.P.filters, nil, OnAH)
        end
        -- one with none on the AH that its Blueprint can make (FRV-454): the recipe is a candidate (blueprintNone)
        local viaBlueprint = stationNone and not stationOver and BlueprintsCover(row.craft) and stationNone or nil
        if viaBlueprint then stationNone = nil end
        -- units you hold of a recipe whose station is over your skill (or, FRV-407, not on the AH) stay a Stock pick, as
        -- with the options off (review round 1): listing them needs no station; the reason names what the station lacks
        local overStock = holder and (stationOver and string_format("needs %s %d for %s (you have %d)",
            stationOver.prof or "?", stationOver.req or 0, FM.StationName(stationOver.name), stationOver.skill or 0)
            or stationNone and string_format("needs %s: none on the AH now", FM.StationName(stationNone.name))) or nil
        if FM.IsExcluded(row.key) then
            return nil, "excluded"
        elseif RarityOut(row.key) then
            return nil, why[row.key]
        elseif PP.P.filters.noCraft and (not holder or (PP.P.filters.noVendor and PP.P.filters.noFlip)) then
            -- Exclude crafting (FRV-209): no craft, wait or recipe to learn; units you hold stay a Stock pick (below),
            -- unless every kind is excluded: then the plan is empty (review round 5)
            return nil, "crafting is off (Exclude crafting)"
        elseif row.craft.specNeed then
            -- a recipe of a specialization you have not chosen can't be learned yet (FRV-110, FRV-536)
            return nil, string_format("needs the %s specialization", FM.SpecFullName(row.craft.specNeed))
        elseif listedWhy then
            return nil, listedWhy
        elseif not row.sell then
            return nil, "no price to sell at"
        elseif row.missing or not row.cost or not row.parts then
            return nil, "a material has no price"
        end
        if TooLittle(row) then heldLook = HeldLook(row, foreign, stationsOk and not stationOver and not stationNone) end
        -- (FRV-792) units you still hold of a craft a plan made from held materials alone: their listing stays the pick
        -- once no materials are left for another one
        local finished = holder and row.learned and not foreign and PP.P.soldBack[row.key] ~= nil
        if TooLittle(row) and not heldLook and not finished and not MayWait(row) then
            local makes = FM.CraftYield(row.craft)
            return nil, UnderProfit((row.profit or 0) / makes, row.cost / makes)
        elseif not FM.CraftInProf(row.craft, PP.P.prof) then
            -- the profession dropdown limits crafts and recipes only, vendor resells and flips stay
            return nil, "another profession is chosen in the marketplace"
        elseif foreign then
            -- the character dropdown (FRV-622)
            if holder then return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = OUT_OF_SCOPE } end
            return nil, OUT_OF_SCOPE
        elseif PP.P.filters.noCraft then
            -- Exclude crafting keeps what you hold of it (review round 3): a Stock pick lists it, nothing is made or learned
            return { kind = "craft", row = row, stockOnly = true, stockOf = holder }
        elseif (PP.P.filters.skillUp or 0) > 0 and (not FM.SkillUpPasses(row.craft, PP.P.filters.skillUp)
            or holder and not row.craft.later and OnlyInfo(row)) then
            -- Skill up (FRV-291): a recipe under the color chosen makes no craft, wait, learn or level pick; units of it
            -- you hold can still be a Stock pick, as with Exclude crafting (listing them crafts nothing), also of one you
            -- cannot learn yet (FRV-1335)
            local skillWhy = SkillUpWhy(row.craft)
            if holder then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = skillWhy }
            else
                return nil, skillWhy
            end
        elseif not stationsOk then
            -- a crafting station you do not have that the filters do not let count (FRV-362): no craft, wait, learn or
            -- level pick; units of it you hold can still be a Stock pick (listing them needs no station)
            if holder then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = stationWhy }
            else
                return nil, stationWhy
            end
        elseif row.learned and (stationOver or stationNone) then
            -- a station that asks for more skill than yours, within the cap (FRV-362), or one you lack with none on the
            -- AH while Include not learned crafting stations is checked (FRV-407): information only, as a recipe to level
            -- for; no gold of the plan (units of it you hold: their Stock pick)
            if overStock then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = overStock }
            else
                return { kind = "level", row = row, learnCost = 0, station = stationOver, none = stationNone }
            end
        elseif finished and TooLittle(row) and not heldLook and not MayWait(row) then
            local makes = FM.CraftYield(row.craft)
            return { kind = "craft", row = row, stockOnly = true, stockOf = holder,
                stockWhy = UnderProfit((row.profit or 0) / makes, row.cost / makes) }
        elseif row.learned then
            -- too little now, but listed later at 95% of its usual price it would earn: only a wait can make it a pick.
            -- buyStation: the station the plan buys for it (FRV-407: picks that need the same one share it)
            -- blueprintNone (FRV-454): a station it lacks with none on the AH comes from its Blueprint
            -- heldLook, heldOnly (FRV-782): judged from the materials you hold too, or (no wait could earn) from them alone;
            -- that look buys no station
            local heldOnly = heldLook and not MayWait(row) or nil
            return { kind = "craft", row = row, dipOnly = TooLittle(row) or nil,
                buyStation = not heldOnly and BuyStation(row.craft) or nil, blueprintNone = viaBlueprint,
                heldLook = heldLook, heldOnly = heldOnly, holder = holder }
        elseif not PP.P.filters.learn then
            return nil, "recipes to learn are off (Include not learned recipes)"
        elseif row.craft.camping and not PP.P.filters.stations then
            -- a Camping recipe (a crafting station's Blueprint, FRV-454) is learned only with its filter checked
            return nil, "a crafting station's Blueprint (Include not learned crafting stations)"
        else
            local l, notWhy = Learnable(row)
            -- a recipe to level for keeps the station as information (FRV-407): no Blueprint for it
            if l and l.kind == "level" and viaBlueprint then
                stationNone, viaBlueprint = viaBlueprint, nil
                overStock = overStock or (holder and string_format("needs %s: none on the AH now",
                    FM.StationName(stationNone.name))) or nil
            end
            if l and overStock then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = overStock }
            elseif l then
                -- a station over your skill (FRV-362), or one with none on the AH (FRV-407), makes a recipe you could learn
                -- now information only too
                local info = stationOver or stationNone
                return { kind = info and "level" or l.kind, row = row, dipOnly = TooLittle(row) or nil, learnCost = l.price, req = l.req, rank = l.rank,
                    skill = l.skill, level = l.level, charLevel = l.charLevel,
                    where = l.where, ah = l.ah, pattern = l.pattern, repNeed = l.repNeed, barter = l.barter,
                    costs = l.costs, paidIn = l.paidIn, station = stationOver,
                    none = stationNone, buyStation = not info and l.kind ~= "level" and BuyStation(row.craft) or nil,
                    blueprintNone = viaBlueprint, route = l.route, holder = holder }
            else
                return nil, notWhy
            end
        end
    end
    -- One candidate per product (FRV-622): of the characters that count those whose own numbers pass, a craft one of them
    -- knows before a recipe to learn, then units to list, then a recipe to level for; the first in their order
    -- (FM.SortCrafters) crafts or learns it, the others are named with it (crafters). Returns it, or nil and why none is
    local function Crafted(base)
        local rows = FM.CrafterRows(base, PP.P.char)
        local best, group, byRow, first, stock = nil, {}, {}, nil, nil
        local info, infoWhy = {}, nil -- those to level for that only inform (OnlyInfo), and why one is not even that
        local function Take(row, foreign)
            local c, notWhy = Judge(row, foreign)
            -- a recipe not learned that earns too little now is a candidate only to learn it and wait (FRV-748): none to
            -- level for, and the units held of it are no Stock pick, as before
            if c and not row.learned and c.kind ~= "learn" and TooLittle(row) then
                local makes = FM.CraftYield(row.craft)
                c, notWhy = nil, UnderProfit((row.profit or 0) / makes, row.cost / makes)
            end
            if row.craft.later and not (c and c.kind == "level") then
                infoWhy = infoWhy or notWhy or c and c.stockWhy -- (units held of its item were no Stock pick before)
            elseif c and c.kind == "level" and OnlyInfo(row) then
                info[#info + 1], byRow[row] = row, c
            elseif c then
                -- (a craft judged from held materials alone, FRV-782, after every other use of the item: the look may
                -- give no pick, and then nothing else may be lost for it)
                local tier = c.heldOnly and 5 or c.stockOnly and 3 or (c.kind == "craft" and 1 or c.kind == "learn" and 2 or 4)
                if tier == 3 then stock = stock or c end
                if not best or tier < best then best, group = tier, {} end
                if tier == best then group[#group + 1], byRow[row] = row, c end
            else
                first = first or notWhy
            end
        end
        for _, row in ipairs(rows) do
            Take(row, false)
        end
        -- the character chosen has no craft of it, but another one knows the recipe: the units it holds stay a Stock
        -- pick, whether or not it has the recipe still to learn (review round 1 of PR 231)
        if best ~= 1 and best ~= 3 then
            local mine, others = {}, not rows[1] and { base } or FM.CrafterRows(base)
            for _, row in ipairs(rows) do mine[row] = true end
            for _, row in ipairs(others) do
                if not mine[row] and (row.learned or not rows[1]) and not row.craft.later then
                    Take(row, true)
                    break
                end
            end
        end
        if not best and info[1] then best, group = 4, info end
        local c = byRow[group[1]]
        if group[2] then
            if PP.P.asked then PP.P.asked.clock = true end -- (their order goes by where they are)
            local sorted, entries = FM.SortCrafters(group, function(row) return byRow[row].route end)
            -- (one who earns now, with a better yield, before one who could only wait: FRV-748)
            c = byRow[sorted[1]]
            for i, row in ipairs(sorted) do
                if not byRow[row].dipOnly then
                    c = byRow[row]
                    table.insert(entries, 1, table.remove(entries, i)) -- the Character column names the pick's one first
                    break
                end
            end
            if best ~= 3 then c.crafters = entries end
        end
        -- a recipe to learn one of them knows already: when learning it gives no pick (it does not pay back), the units
        -- held are the pick (EvaluateKind; review round 2 of PR 231)
        if best == 2 then c.orStock = stock end
        return c, not c and (first or infoWhy or OUT_OF_SCOPE) or nil
    end
    for _, base in ipairs(Rows(out.crafts)) do
        Break()
        local c, notWhy = FM.PicksCandidate(out, base, Crafted)
        if c then
            list[#list + 1] = c
        else
            why[base.key] = notWhy
        end
    end
    FM.PicksHolder(nil) -- vendor resells and flips: the logged-in character's stock
    for _, row in ipairs(Rows(out.vendor)) do
        Break()
        local listedWhy = ListedOut(row)
        if FM.IsExcluded(row.key) then
            why[row.key] = "excluded"
        elseif RarityOut(row.key) then
            -- the reason is set
        elseif PP.P.filters.noVendor then
            why[row.key] = "vendor resells are off (Exclude vendor flips)"
        elseif listedWhy then
            why[row.key] = listedWhy
        elseif not row.sell or row.sell > 10 * row.vendorUnit then
            why[row.key] = "AH price over 10x the vendor price looks like an outlier"
        else
            list[#list + 1] = { kind = "vendor", row = row, kept = FM.PicksKept(out, row) }
        end
    end
    for _, row in ipairs(Rows(out.flips)) do
        Break()
        local listedWhy = ListedOut(row)
        if FM.IsExcluded(row.key) then
            why[row.key] = "excluded"
        elseif RarityOut(row.key) then
            -- the reason is set
        elseif PP.P.filters.noFlip then
            -- Exclude AH flips (FRV-209)
            why[row.key] = "AH flips are off (Exclude AH flips)"
        elseif PP.P.filters.noDip and row.kind == "dip" and HeldOf(row.key) <= 0 then
            -- Exclude dip flips (FRV-259, on by default): a Dip buys now and lists once the price is back. Units of it you
            -- hold buy nothing: they stay a candidate for their Stock, wait (review round 1 of PR 105)
            why[row.key] = "dip flips are off (Exclude dip flips)"
        elseif listedWhy then
            why[row.key] = listedWhy
        elseif FM.HasVariants(row.key) or FM.SuffixUnknown(row.key) then
            why[row.key] = "has \"of the ...\" variants the scan can't tell apart"
        elseif FM.FlipStale(row, PP.P.now) then
            -- old prices (FRV-135): the cheap units are probably gone; a search of the item at the AH makes them new
            local _, _, at = FM.FlipStale(row, PP.P.now)
            why[row.key] = string_format("its prices are from %s: too old for %s flip (a new scan or an AH search of it helps)",
                Clock(at), row.kind == "dip" and "a Dip" or (row.kind == "buyout" and "a Buy-out" or "an Underpriced"))
        else
            list[#list + 1] = { kind = "flip", row = row }
        end
    end
    -- FRV-248: units you bought for a Dip pick (R.dipWaits, RememberDips) once the item is no Flip row: a Stock, wait
    -- at the Dip's target while you hold them and the 48 hours since its plan last; bought after that plan only
    local flipRow = {}
    for _, row in ipairs(out.flips or EMPTY) do flipRow[row.key] = true end
    local dips = FM.R().dipWaits
    FM.MendDipWaits(dips)
    local me = FM.PlayerName()
    for _, e in pairs(type(dips) == "table" and not PP.P.filters.noFlip and dips or EMPTY) do
        local key = type(e) == "table" and e.k or nil
        if type(key) == "string" and (not only or only[key]) and not flipRow[key] and e.c == me and type(e.t) == "number" and type(e.z) == "number"
            and PP.P.now - e.t < 48 * 3600 and not FM.IsExcluded(key) and not FM.TableRarityHidden("picks", key)
            and Yours(key) <= 0 and HeldOf(key) > 0
            and (e.b or BoughtSince(key, e.t) > 0) then
            local v = PP.P.view.Get(key) or EMPTY
            local ladder = Ladder(key)
            local row = { key = key, usual = math_floor(e.z / TARGET + 0.5), -- z is 95% of the usual price
                sell = ladder[1] and math_max(1, ladder[1][1] - 1) or e.z, qty = tonumber(v.qty) or 0,
                own = tonumber(v.own) or 0, sold12 = FM.ItemDemand(key, PP.P.nowMinutes).sold }
            list[#list + 1] = { kind = "flip", row = row, dipHeld = e }
        end
    end
    -- an item vendors sell is no AH flip (FRV-233, FM.FlipOf), and a flip an AH search since the snapshot shows gone has
    -- no Flip row (FRV-390, trade/calc/Reading.lua FlipRowNow): said where nothing else speaks for the item, so a vendor resell
    -- of it keeps its own reason
    local listed = {}
    for _, c in ipairs(list) do listed[c.row.key] = true end
    -- the recipes over the cap of every character's rank (FRV-1335): one to level for where the item has no other candidate
    for _, base in ipairs(Rows(out.learn)) do
        local key = base.key
        if base.craft.later and not listed[key] and not PP.P.want[key] then
            Break()
            local c, notWhy = FM.PicksCandidate(out, base, Crafted)
            if c then list[#list + 1], listed[key] = c, true else why[key] = why[key] or notWhy end
        end
    end
    for _, whyOf in ipairs({ out.flipVendorWhy or EMPTY, out.flipGoneWhy or EMPTY }) do
        for key, text in pairs(whyOf) do
            if not why[key] and not listed[key] then why[key] = text end
        end
    end
    return list
end

local function EvaluateKind(c)
    -- the character whose stock it uses (FRV-622): the one that crafts it, or the one whose units a Stock pick lists
    local craft = c.row and c.row.craft
    FM.PicksHolder(c.stockOf or (craft and craft.other and craft.char or nil))
    if c.kind == "vendor" then return EvaluateVendor(c) end
    if c.kind == "flip" then return EvaluateFlip(c) end
    -- (FRV-454, review rounds 1 and 2 of PR 180) a station's Blueprint taken over one on the AH (Tools: its charge was
    -- less) that gives no pick for its payback or profit, or only the Stock pick of your units as its gold is short:
    -- judged again buying the one on the AH, kept when that gives a pick (one that crafts, over a Stock pick); never for
    -- a recipe whose other station only its Blueprint can make (blueprintNone)
    PP.P.blueprintOverAH = nil
    -- (FRV-1003) A pick that crafts a material at a camp station which costs something, or which leaves its own crafts there too
    -- little time (FRV-1004), is judged once more buying that material (P.campNo): the better of the two stays, one that
    -- crafts before a Stock pick, then the higher score. Your own pick that crafts one nobody sells although its station does
    -- not fit (P.campForced) is judged once more with that station (P.campYes): in its steps, notes and costs
    local function Stationed(of)
        PP.P.campTry, PP.P.campForced = nil, nil
        local pick, why = EvaluateCraft(of)
        local no, yes = PP.P.campTry, PP.P.campForced
        PP.P.campTry, PP.P.campForced = nil, nil
        if no or yes then
            local tried, past, units = PP.P.tried, PP.P.pastPct, PP.P.judged
            PP.P.pastPct, PP.P.campNo, PP.P.campYes = nil, not yes and no or nil, yes
            local ok, again, againWhy = pcall(EvaluateCraft, of)
            local forced = PP.P.campForced
            PP.P.campNo, PP.P.campYes, PP.P.campTry, PP.P.campForced = nil, nil, nil, nil
            if not ok then error(again, 0) end
            local stock, stockAgain = pick and pick.kind == "stock", again and again.kind == "stock"
            if yes and again then return again, againWhy end
            local better = again and not forced
                and (not pick or stock and not stockAgain or stock == stockAgain and again.score > pick.score)
            if better or not pick and not why then return again, againWhy end
            PP.P.tried, PP.P.pastPct, PP.P.judged = tried, past, units
        end
        return pick, why
    end
    -- (FRV-635) planned past the % for the amount per pick, which its crafts did not reach: judged again by the % alone.
    -- of: the candidate, c or its Stock pick (c.orStock)
    local function Judged(of)
        PP.P.pastPct = nil
        local pick, why = Stationed(of)
        if PP.P.pastPct and (not pick or (pick.kind == "stock" and not of.stockOnly)) then
            PP.P.byPct = true
            local ok, again, againWhy = pcall(Stationed, of)
            PP.P.byPct = nil
            if not ok then error(again, 0) end
            if again then pick, why = again, againWhy end -- none again: the first reason says what it earns and why
        end
        return pick, why
    end
    -- (FRV-784) A craft whose price has risen counts at less the more of it a pick lists: none at the batch the plan would
    -- take, it is judged again for 3 units, then for 1 (FM.WEEK.TRIES, never more than before: P.judged); the first that
    -- is a pick stays, a Stock pick only until one of them crafts. None at all: the last reason, of the units that count
    -- the most, but with an amount per pick the first, as fewer units earn less of it
    local function Craft(of)
        of = of or c
        PP.P.most, PP.P.judged = nil, nil
        local pick, why = Judged(of)
        local units, tried = PP.P.judged, PP.P.tried
        local function Open() return not pick or (pick.kind == "stock" and not of.stockOnly) end
        for _, n in ipairs(units and Open() and FM.WEEK.TRIES or EMPTY) do
            n = math_max(n, of.row.craft.makes or 1) -- one craft at least
            if n < units and Open() then
                PP.P.most = n
                local ok, again, againWhy = pcall(Judged, of)
                PP.P.most = nil
                if not ok then error(again, 0) end
                units = n
                if again and (not pick or again.kind ~= "stock") then
                    pick, why, tried = again, againWhy, PP.P.tried
                elseif not pick and not PP.P.profit.amount then
                    why, tried = againWhy, PP.P.tried
                end
            end
        end
        PP.P.tried = tried
        return pick, why
    end
    -- (FRV-782) The look at a craft that earns too little at the AH's material prices while you hold materials of it: judged
    -- from those alone (P.heldOnly: nothing is bought), at what they bring sold back after the cut (StockValue); what you
    -- paid decides nothing. A pick only when it buys nothing (fromHeld), of at most the crafts they cover. The reason when
    -- they bring more sold back: both numbers (c.heldWhy, kept: each later look of the plan would count them again)
    local function HeldLook()
        local row = c.row
        local yield, sure = FM.CraftYield(row.craft), row.craft.makes or 1
        local function Why(under)
            if not c.heldWhy then
                local most = 500 -- crafts counted
                local plan = PlanCraft(row, math.huge, most * sure, nil, true, 0, 0)
                local brings, sells = plan.value / math_max(1, plan.runs), row.sell * (1 - AH_CUT) * yield
                c.heldWhy = string_format("You hold materials for %s: sold back they bring %s a craft, crafted %s after the cut",
                    Count(plan.runs) .. (plan.runs >= most and "+" or ""), M(brings), M(sells))
                    .. (sells > brings and "; " .. under or "")
            end
            return c.heldWhy
        end
        local function Judge()
            local one = PlanCraft(row, math.huge, sure, nil, true, 0, 0, FM.CampMats(row, c))
            if one.runs < 1 then return nil, c.heldLook end -- an earlier pick of the plan uses them
            local cost = one.value / yield
            local unit = row.sell * (1 - AH_CUT) - cost
            local w = WaitInfo(row, Demand(row.key))
            if not (w and w.pays) and not Earns(unit, cost) then return nil, Why(UnderProfit(unit, cost)) end
            PP.P.heldLook = { cost = cost, Why = Why }
            local pick, why = Craft()
            if pick and pick.fromHeld then
                pick.soldBack = true -- judged this way again while its plan is held (FRV-768)
                table.insert(pick.reasons, 1, { "n", "Crafted from the materials you hold, counted at what they bring sold back: "
                    .. "at the AH's material prices it would not earn your minimum profit.", GREY })
                return pick
            end
            return nil, not pick and why or c.heldLook -- (one that still buys a tool or a station is none)
        end
        local was = PP.P.heldOnly
        PP.P.heldOnly = true
        local ok, pick, why = pcall(Judge)
        PP.P.heldOnly, PP.P.heldLook = was, nil
        if not ok then error(pick, 0) end
        return pick, why
    end
    -- (FRV-792) No pick of a craft a plan made from held materials alone (the look above finds none left, or they bring more
    -- sold back; no wait either): the units of it you still hold are listed, without them the reason stays
    local function Finished(pick, why)
        if pick or c.kind ~= "craft" or c.stockOnly or c.set or not PP.P.soldBack[c.row.key] or HeldOf(c.row.key) <= 0 then
            return pick, why
        end
        local dipOnly = c.dipOnly
        c.stockOnly, c.stockWhy, c.dipOnly = true, why, nil
        local ok, held = pcall(Craft)
        c.stockOnly, c.stockWhy, c.dipOnly = nil, nil, dipOnly
        if not ok then error(held, 0) end
        return held, why
    end
    if c.heldOnly then return Finished(HeldLook()) end
    local pick, why = Craft()
    if not pick and c.heldLook then
        -- it could wait, but that gives no pick: what you hold may earn now
        local held, heldWhy = HeldLook()
        if held then return held end
        why = c.heldWhy and heldWhy or why
    end
    if (not pick or (pick.kind == "stock" and not c.stockOnly)) and PP.P.blueprintOverAH and not c.blueprintNone
        and not PP.P.noBlueprint then
        PP.P.noBlueprint = true
        local ok, again, againWhy = pcall(Craft)
        PP.P.noBlueprint = nil
        if not ok then error(again, 0) end
        if not pick or (again and again.kind ~= "stock") then pick, why = again, againWhy end
    end
    -- a recipe whose station only its Blueprint can make (FRV-454): when that gives no pick, the units of it you hold
    -- stay a Stock pick, as with none on the AH before (FRV-407: listing them needs no station; review round 1 of PR 180)
    if not pick and c.blueprintNone and c.kind ~= "level" and not c.stockOnly and HeldOf(c.row.key) > 0 then
        local kind = c.kind
        c.kind, c.stockOnly, c.stockWhy = "craft", true, why
        local ok, held, heldWhy = pcall(Craft)
        c.kind, c.stockOnly, c.stockWhy = kind, nil, nil
        if not ok then error(held, 0) end
        pick, why = held, heldWhy
    end
    -- a recipe to learn that gives no pick while another of your characters knows it (FRV-622): its units you hold are
    -- the pick, as without your own recipe (Candidates); the reason stays the recipe's when they are none either
    if not pick and c.orStock then
        c.orStock.of = c -- whose step its note out of scope names
        FM.PicksHolder(c.orStock.stockOf)
        pick = Craft(c.orStock)
    end
    return Finished(pick, why)
end

-- The deposit of a pick's listing (FRV-250): its units for its length (FRV-830): 2h (depositUnit), else 8h, as Deposit8
-- reads them (the deposits you paid, else the
-- vendor price, else the share of the price your invoices show)
local function ListingDeposit(pick)
    local n = pick.listUnits or 0
    if n <= 0 or not pick.listAt then return 0 end
    return math_floor(n * (pick.depositUnit or Deposit8(pick.key, pick.listAt)) + 0.5)
end

-- Why a pick is none when its deposit does not fit in your gold left (FRV-250); the start tells it from the others
local DEPOSIT_SHORT = "your gold left"
local function DepositShort(dep)
    return string_format("%s (%s) does not pay for it with the deposit of its listing (%s)", DEPOSIT_SHORT,
        M(math_max(0, PP.P.goldLeft - (PP.P.goldAhead or 0))), M(dep))
end
local function IsGoldShort(reason)
    return reason ~= nil and (reason == NoGold() or string_sub(reason, 1, #DEPOSIT_SHORT) == DEPOSIT_SHORT
        or string_sub(reason, -#" buys no more)") == " buys no more)")
end

-- Whether a candidate was refused for its share of the gold (FRV-243): too little gold, or a flip that can buy only part
-- of the cheap listings it must buy (its batch can limit that too: judged again, a larger share then does not help). By
-- the reasons' fixed starts: a reason saved in an earlier step names that step's share (review round 1 of PR 109)
local function ShareRefused(reason)
    if type(reason) ~= "string" then return false end
    return reason:find("^one pick's share %(") ~= nil or reason:find("^the plan's gold %(") ~= nil
        or string_sub(reason, 1, #DEPOSIT_SHORT) == DEPOSIT_SHORT or reason:find(": this pick can buy ", 1, true) ~= nil
        or string_sub(reason, -#" buys no more)") == " buys no more)" -- under the amount per pick (FM.PickShareNote)
end

-- A pick whose gold the plan does not hold to it: your number of a set pick (FRV-188), a recipe to level for (no gold
-- of the plan) and a carried pick with progress since its plan (its gold is spent already or due)
local function GoldFree(c, pick)
    local key = c.row and c.row.key
    if (key and PP.P.want[key]) or c.kind == "level" or pick.kind == "level" then return true end
    local carry = key and FM.PicksCarry(c)
    return carry ~= nil and carry.keep == true
end

-- A pick's time (FRV-368, measured in FRV-366; COUNT.TIME): the seconds it takes whatever its size and the seconds that
-- grow with it. Stock and "Stock, wait": its listing, and the mails grow; a flip and a vendor resell: one item bought and
-- its listing, the mails grow; a craft (and Craft and wait): each material bought on the AH (pick.buys, vendor
-- materials none), the craft and its listing, and its crafts (cast + 0.5 s each, with the materials it crafts itself as
-- FM.CraftRowSeconds counts them; 13 s where the client does not tell the cast) and the mails grow; a recipe to learn:
-- as its craft, and the learning. The mails: one per unit of an item, 3 for a commodity (pick.commodity). c: the pick's
-- candidate (its row: the recipe)
function FM.PickSeconds(pick, c)
    local TIME = COUNT.TIME
    local units = math_max(0, tonumber(pick.listUnits) or tonumber(pick.batch) or 0)
    local mails = TIME.MAIL * (pick.commodity and TIME.COMMODITY_MAILS or units)
    if pick.kind == "stock" then return TIME.POST, mails end
    if pick.kind == "flip" or pick.kind == "vendor" then return TIME.BUY + TIME.POST, mails end
    local fixed = #(type(pick.buys) == "table" and pick.buys or EMPTY) * TIME.BUY + TIME.CRAFT + TIME.POST
    if pick.kind == "learn" then fixed = fixed + TIME.LEARN end
    local row = type(c) == "table" and type(c.row) == "table" and c.row or EMPTY
    local cast = FM.CraftRowSeconds and FM.CraftRowSeconds(row, TIME.CAST) or TIME.CAST
    return fixed, math_max(0, tonumber(pick.runs) or 0) * cast + mails
end

-- The lines of One listing that say what a pick earns
local EARNS = { ["Price back"] = true, ["Profit per item"] = true, ["Worst case per item"] = true, ["Worst case"] = true }

-- One candidate judged in the plan's state now. The minimum profit is the Picks row's Profit (FRV-126,
-- Earns in each evaluator); the settings panel's "Market table: minimum profit per item" no longer applies here.
-- P.tried: what a craft or a flip would buy, kept for a candidate that drops out (FRV-133). P.underMin: the smallest score
-- refused it, or one of its ways to be a pick (FRV-1141)
local function Evaluate(c)
    PP.P.tried, PP.P.underMin = nil, nil
    FM.TimingCount(PP.P.timing, "evals")
    -- your max prices of a pick you added (FRV-381): Buy and EvaluateFlip read them for this candidate only
    PP.P.caps = c.set and type(c.set.prices) == "table" and c.set.prices or nil
    local craft = c.row and c.row.craft
    local pick, reason = EvaluateKind(c)
    if not pick then return pick, reason end
    -- the deposit of its listing (FRV-250): without "Allow a budget over your gold" what a pick buys and its
    -- deposit fit in the gold the plan has left (P.goldLeft: your gold less what the picks before it buy and their
    -- deposits; less too what your set picks still to come need with their deposits, P.goldAhead, review round 2 of
    -- PR 108), so a plan of 100% never needs more gold than you have when you post. A pick over it is judged again with
    -- that much less gold; none when it still does not fit
    local dep = ListingDeposit(pick)
    local room = PP.P.goldLeft - (PP.P.goldAhead or 0)
    if dep > 0 and (pick.invest or 0) + dep > room and not GoldFree(c, pick) then
        local perPick, left = PP.P.perPick, PP.P.budgetLeft
        PP.P.perPick = math_max(0, math_min(perPick, room - dep))
        PP.P.budgetLeft = math_max(0, math_min(left, room - dep))
        local noGold = NoGold()
        local ok, again, why = pcall(EvaluateKind, c)
        PP.P.perPick, PP.P.budgetLeft = perPick, left
        if not ok then error(again, 0) end
        if again and (again.invest or 0) + ListingDeposit(again) > room then again, why = nil, nil end
        if not again then
            if why == nil or why == noGold then return nil, DepositShort(dep) end
            return nil, why
        end
        pick, dep = again, ListingDeposit(again)
    end
    FM.PicksAhead(pick, c) -- a recipe out of reach: learned after its materials are bought (FRV-1305)
    pick.deposit = dep
    pick.listHours = pick.listHours or LISTING_HOURS -- how long its listing runs: a flip's 8h, else FM.PickListing's (FRV-830)
    if craft then
        -- who crafts or learns it (the Character column, FRV-622), in their order; a Stock pick of another character's
        -- units is that character's to list
        pick.crafters = c.crafters or { FM.CrafterEntry(c.row) }
        if pick.kind == "stock" then
            local who = FM.CrafterPlain(PP.P.holder or PP.P.me)
            pick.crafters = { who }
            if PP.P.holder then pick.char, pick.charClass = PP.P.holder, who.class end
        end
    end
    -- its time (FRV-368): the seconds it takes whatever its size and those that grow with it, for the Picks formula
    pick.commodity = Demand(pick.key).commodity
    pick.secsFixed, pick.secsGrow = FM.PickSeconds(pick, c)
    pick.secs = math_max(1, pick.secsFixed + pick.secsGrow)
    -- its tooltip names the deposit in One listing, before what it earns (FRV-547), else at the end of its lines
    if dep > 0 and type(pick.reasons) == "table" then
        local at, inside
        for i, line in ipairs(pick.reasons) do
            if inside and (line[1] == "l" and EARNS[line[2]] or line[1] == "h" or line[1] == "s") then at = i break end
            if line[1] == "h" and line[3] == "listing" then inside = true end
        end
        table.insert(pick.reasons, at or (#pick.reasons + 1), { "l", "Deposit", M(dep) .. GREY .. string_format("  for %dh|r",
            pick.listHours) })
    end
    -- what the buy step's purchases are, for FM.PickPurchases (review round 1)
    if pick.buyStep and pick.trial then pick.purchases = Purchases(pick.trial) end
    -- the Amount column (FRV-154): what a craft makes ("make N") and what a vendor resell or a flip buys, both yours to
    -- set (amountEdit; a set pick, FRV-188, takes your number and the plan is made again around it); a Stock pick's
    -- units are what you hold; a recipe to learn has one only with your number (FRV-381: added to Picks from Learn), a
    -- recipe to level for none. amountStep: the step a note on a short amount goes behind
    if pick.kind == "craft" or pick.kind == "wait" or (pick.kind == "learn" and PP.P.want[pick.key]) then
        pick.amount, pick.amountEdit, pick.amountStep = pick.made, true, pick.makeStep
    elseif pick.kind == "vendor" or pick.kind == "flip" then
        pick.amount, pick.amountEdit, pick.amountStep = (pick.listUnits or 0) - (pick.held or 0), true, 1
    elseif pick.kind == "stock" then
        pick.amount = pick.listUnits
    end
    pick.goalFrom = PP.P.asOf or PP.P.now -- its progress counts from here (a vendor flip's and a Stock pick's, FM.PickGoal)
    pick.steps = pick.steps or {}
    if pick.listAt then
        local held = pick.held or 0
        -- units of it on your other characters (FRV-11) are mailed before they are listed: "mail 20 Hillman's Cloak from
        -- Bankalt to Miner"; another character's recipe (FRV-12) gets those not on it, yours too
        if held > 0 then
            local _, _, _, onChars, chars = StockWhere(held, pick.key, true, nil, pick.char)
            if onChars > 0 then
                pick.steps[#pick.steps + 1] = string_format("mail %s %s from %s to %s", Count(onChars), Name(pick.key),
                    chars, tostring(pick.char or FM.PlayerName()))
            end
        end
        if pick.kind == "stock" then
            pick.steps[#pick.steps + 1] = string_format("list your %s at %s for %dh", Count(held), M(pick.listAt), pick.listHours)
        elseif held > 0 then
            -- what you hold goes with the new units: "list 12 at 1g for 8h (5 you hold)"
            pick.steps[#pick.steps + 1] = string_format("list %s at %s for %dh (%s you hold)", Count(pick.listUnits or held),
                M(pick.listAt), pick.listHours, Count(held))
        else
            pick.steps[#pick.steps + 1] = string_format("list at %s for %dh", M(pick.listAt), pick.listHours)
        end
    end
    return pick, reason
end

-- Handed on to the files after this one
PP.Learnable, PP.TooLittle, PP.Candidates, PP.DEPOSIT_SHORT = Learnable, TooLittle, Candidates, DEPOSIT_SHORT
PP.IsGoldShort, PP.ShareRefused, PP.GoldFree, PP.Evaluate = IsGoldShort, ShareRefused, GoldFree, Evaluate

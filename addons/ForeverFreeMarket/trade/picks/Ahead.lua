local _, FM = ...

-- A recipe that is out of reach (FRV-1305): a higher skill, character level or reputation than its character has, or a way
-- to learn it without a price now. The plan never picks one by itself (Learnable in trade/picks/Pass.lua), but what you ask
-- for yourself goes by your number alone: a pick you added ("Add item to Picks...", SetCandidate) and the materials sent to
-- the sniper ("Items to make", "Snipe materials...", trade/AddPick.lua). Here: the way it will be learned, the line that says
-- what it takes, the place of learning among the pick's steps, and a product the AH never listed
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local table_insert = table.insert
local table_remove = table.remove
local table_concat = table.concat
local string_format = string.format
local math_max = math.max

local EMPTY, M, Name, Ladder = PP.EMPTY, PP.M, PP.Name, PP.Ladder

-- A text without color codes: the lines here are colored as a whole
local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- A place without its coordinates
local function NoCoords(where)
    return (tostring(where):gsub("%s*%([%d%.]+, [%d%.]+%)$", ""))
end

---------------------------------------------------------------- the way it will be learned

-- Whether way a is the better one: no reputation in the way, then one with a known price, the cheaper, the lower skill
local function Better(a, b)
    if (a.repNeed == nil) ~= (b.repNeed == nil) then return a.repNeed == nil end
    if (a.noPrice == nil) ~= (b.noPrice == nil) then return a.noPrice == nil end
    if a.price ~= b.price then return a.price < b.price end
    return a.req < b.req
end

-- How the recipe of a row will be learned once it can be, in the form of Learnable's ways (trade/picks/Pass.lua): ahead =
-- true, noPrice = true for one whose price nobody knows now (it counts 0). One without a known way has no route
local function AheadWay(row)
    local craft = row.craft
    local level = PP.P.level
    if craft.other then level = craft.charLevel end
    local best
    for _, route in ipairs(craft.learnAll or craft.learn or EMPTY) do
        local price
        if route.kind == "ah" then
            local ladder = Ladder(route.key)
            price = ladder[1] and ladder[1][1]
        elseif not route.unvisited then
            price = FM.LearnRoutePrice(row, route)
        end
        local way = { price = price or 0, noPrice = not price or nil, req = tonumber(route.req) or 0, est = route.est or nil,
            level = tonumber(route.level) or 0, ah = route.kind == "ah", pattern = route.kind == "ah" and route.key or nil,
            where = route.kind == "ah" and "pattern on the AH" or route.where or "?",
            repNeed = FM.RouteRepLocked and FM.RouteRepLocked(craft, route) or nil,
            barter = route.kind == "vendor" and route.barter or nil, costs = route.costs,
            paidIn = route.costs and FM.RouteCostsText(route) or nil, route = route }
        if not best or Better(way, best) then best = way end
    end
    best = best or { price = 0, noPrice = true, req = 0, level = 0, ah = false, where = "?" }
    best.kind, best.ahead, best.skill, best.charLevel = "learn", true, tonumber(craft.skillNow) or 0, level
    return best
end

---------------------------------------------------------------- what it takes, in words

-- "Recipe: Pattern on the AH, 2g 49s", "Recipe: Drac Roughcut, Duskwood, price not known yet"
local function RecipeText(craft, way)
    local route = way.route
    if not route then return "No way to learn its recipe is known" end
    if route.kind == "drop" then return (FM.UnpricedRouteText(craft, route):gsub("^%l", string.upper)) end
    local price = way.paidIn or not way.noPrice and Plain(M(way.price))
        or way.ah and "none listed now" or "price not known yet"
    return "Recipe: " .. (way.ah and "Pattern on the AH" or NoCoords(way.where)) .. ", " .. price
end

-- What a recipe that is not learned yet takes (way: Learnable's or AheadWay's), as a pick keeps it: plain values
function FM.LearnNeed(row, way)
    local craft = row.craft
    return { prof = craft.profName or "skill", req = way.req, est = way.est, skill = way.skill, level = way.level,
        charLevel = way.charLevel, rep = way.repNeed, spec = craft.specNeed, recipe = RecipeText(craft, way),
        who = FM.CraftOtherChar(craft), char = craft.char, noPrice = way.noPrice }
end

-- The skill and the character level its character has now: as last read, else as they were when it was planned
local function Now(need)
    local char = need.char or FM.PlayerName()
    for _, p in ipairs(FM.sources and FM.sources.profs or EMPTY) do
        if p.name == need.prof and p.char == char and tonumber(p.skill) then
            return math_max(p.skill, need.skill or 0), not need.who and FM.PlayerLevel() or need.charLevel
        end
    end
    return need.skill or 0, not need.who and FM.PlayerLevel() or need.charLevel
end

-- What is still out of reach: "Alchemy 130 (you have 58)", "level 30 (you are 22)"; reputation (nil once you have it)
local function Missing(need)
    local skill, level = Now(need)
    local parts = {}
    if (need.req or 0) > skill then
        parts[1] = string_format("%s%s %d (%s %d)", need.est and "about " or "", need.prof, need.req,
            need.who and need.who .. " has" or "you have", skill)
    end
    if level and (need.level or 0) > level then
        parts[#parts + 1] = string_format("level %d (%s %d)", need.level, need.who and need.who .. " is" or "you are", level)
    end
    local rep = need.rep
    if rep and not rep.who and FM.RepMet(rep) then rep = nil end
    return parts, rep
end

-- "You can make it from Alchemy 130 (you have 58). Recipe: Pattern on the AH, 2g 49s": what a recipe you have not learned
-- takes (need: FM.LearnNeed's), without a color and without the last period
function FM.LearnNeedText(need)
    local parts, rep = Missing(need)
    local who = need.who
    local text = parts[1] and string_format("%s can make it from %s", who or "You", table_concat(parts, " and "))
        or who and who .. " has not learned it yet" or "You have not learned it yet"
    if need.spec then text = string_format("%s. It needs the %s specialization", text, need.spec) end
    return text .. ". " .. need.recipe .. (rep and ", needs " .. FM.RepNeedText(rep) or "")
end

-- What keeps the recipe of a pick you added out of reach, for its status; nil for any other pick and once nothing does
function FM.PickAheadText(pick)
    local need = pick.ahead
    if type(need) ~= "table" then return nil end
    local parts, rep = Missing(need)
    if not (parts[1] or rep or need.spec or need.noPrice) then return nil end
    return FM.LearnNeedText(need)
end

---------------------------------------------------------------- its steps

-- "learn its recipe at Alchemy 130 and level 30: Pattern on the AH, 2g 49s"
local function LearnText(need)
    local at = {}
    if (need.req or 0) > 0 then at[1] = string_format("%s%s %d", need.est and "about " or "", need.prof, need.req) end
    if (need.level or 0) > 0 then at[#at + 1] = "level " .. need.level end
    local text = "learn its recipe" .. (at[1] and " at " .. table_concat(at, " and ") or "")
    local place = need.recipe:match("^Recipe: (.+)$")
    text = place and text .. ": " .. place or text .. " (" .. need.recipe:gsub("^%u", string.lower) .. ")"
    return text .. (need.rep and ", " .. FM.StandingName(need.rep.standing) .. " with " .. tostring(need.rep.faction) or "")
end

-- A pick whose recipe is out of reach (c.ahead): its materials come first, then the recipe with the skill it needs, then
-- the crafts. EvaluateCraft put learning first, as for a recipe you can learn now
function FM.PicksAhead(pick, c)
    if not (c.ahead and pick.kind == "learn" and pick.makeStep) then return end
    pick.ahead = c.ahead
    table_remove(pick.steps, 1)
    for _, step in ipairs({ "useStep", "takeStep", "mailStep", "buyStep" }) do
        if pick[step] then pick[step] = pick[step] - 1 end
    end
    pick.learnStep = (pick.stationStep or pick.makeStep) - 1
    table_insert(pick.steps, pick.learnStep, LearnText(c.ahead))
    -- its tooltip's "Learn it": a price nobody knows is none of 0c
    for _, line in ipairs(c.ahead.noPrice and pick.reasons or EMPTY) do
        if line[1] == "l" and line[2] == "Price" then line[3] = "not known yet" end
    end
end

---------------------------------------------------------------- a product without a price

-- A row to plan your own number with: the row, or, when the AH never listed its product, a copy that sells it at what a
-- vendor pays; nil when a material has no price
function FM.AskedRow(row)
    if not (row.cost and row.parts) or row.missing then return nil end
    if row.sell then return row end
    local copy = {}
    for k, v in pairs(row) do copy[k] = v end
    copy.sell, copy.sellSrc = math_max(1, tonumber(FM.VendorPays and FM.VendorPays(row.key)) or 0), "vendor"
    copy.qty, copy.own = copy.qty or 0, copy.own or 0
    return FM.DeriveCraft(copy)
end

-- Why an item you ask for has no candidate: the material nobody has a price of, else in general. crafter: SetCandidate's
function FM.PicksNoRow(out, key, crafter)
    for _, rows in ipairs({ out.crafts or EMPTY, out.learn or EMPTY }) do
        for _, row in ipairs(rows) do
            for _, v in ipairs(row.key == key and FM.CrafterRows(row, crafter) or EMPTY) do
                if v.missing then return "no price is known for " .. Name(v.missing) end
            end
        end
    end
    return "the numbers now have no such pick of it"
end

-- Handed on to the files after this one
PP.AheadWay = AheadWay

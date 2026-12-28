local _, FM = ...

-- What a craft pick has and still needs of each of its materials (FRV-1211): the numbers of its tooltip's materials table
-- ("17/20"), how many crafts they are enough for ("You can make 8 of 10 now."), its craft steps (trade/PickSteps.lua) and the
-- least amount the plan may fall to (trade/PickCut.lua). Nothing here is saved: all of it is worked out from the pick's plan
-- and what you bought, crafted and hold since, so a pick frozen by an earlier version has it too.
--
--   * need: what the crafts left take of a material; of the materials of one the plan crafts itself, what the crafts of that
--     one still to make take
--   * have: the units of this pick, bought for it or of yours its plan set aside, in your bags, bank and mail. It is the need
--     less what is not there yet: still to buy (FM.PickPurchases, with what it buys again), still to craft (FM.CraftsLeft),
--     still to be made by another pick (FM.LinksOf), on your other characters, and gone into another pick's crafts
--     (FM.MissingUnits). So no unit counts for two picks, and none that is gone
--   * a material that a craft takes itself and one of its crafted materials takes too: what is there goes to the craft first

local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local pairs = pairs
local select = select
local string_format = string.format
local table_concat = table.concat
local tonumber = tonumber
local type = type

local EMPTY = {}
local DEEP = 4 -- the most levels of crafted materials under each other
-- What is not there yet of a material, in the order a line of it takes them
local PARTS = { "chars", "craft", "linked", "vendor", "ah", "gone" }

local function Int(n)
    n = tonumber(n)
    return n and n > 0 and math_floor(n + 1e-9) or 0
end

local function Name(key) return tostring(FM.GetName(key)) end
local function Count(n) return FM.FormatCount(n) end

---------------------------------------------------------------- the recipes

-- The recipe of an item as last built. FM.sources goes at a skill-up, a vendor's first visit and more, and is built again by the
-- next pass, which can be long off; what was asked of it before stays known until then
local kept = {}
function FM.KnownCraft(key)
    local byKey = type(FM.sources) == "table" and FM.sources.byKey
    if type(byKey) == "table" then kept[key] = byKey[key] end
    return type(kept[key]) == "table" and kept[key] or nil
end

-- What one craft of a crafted material takes ({ { key, n }, ... }) and makes; nil when its recipe is not known. part: its line
-- of the pick's row, which names them as the plan priced them
local function RecipeOf(key, part)
    local craft = part and (part.src == "craft" and part or part.craftAlt)
    if craft and type(craft.parts) == "table" then return craft.parts, math_max(1, tonumber(craft.makes) or 1) end
    craft = FM.KnownCraft(key)
    if not (craft and type(craft.reagents) == "table") then return nil, 1 end
    return craft.reagents, math_max(1, tonumber(craft.makes) or 1)
end

-- What one craft of a pick takes: its row's materials, else its recipe's
local function PartsOf(pick)
    local row = pick.row or (pick.cand and pick.cand.row)
    if type(row) == "table" and type(row.parts) == "table" and row.parts[1] then return row.parts end
    local craft = FM.KnownCraft(pick.key)
    return craft and type(craft.reagents) == "table" and craft.reagents or nil
end

-- The lines of a pick's materials for so many crafts, a crafted one's own materials right after it. crafts(key): the units of a
-- material the plan crafts itself
local function Lines(list, parts, runs, crafts, depth, above)
    for _, part in ipairs(parts) do
        local n = tonumber(part.n) or 1
        local line = { key = part.key, n = n, need = math_ceil(n * runs - 1e-6), depth = depth, part = part, above = above }
        list[#list + 1] = line
        local made = crafts(part.key)
        if made > 0 and depth < DEEP and not list[part.key] then
            list[part.key] = true -- (once: its crafts are one lot, whatever takes it)
            local subs, makes = RecipeOf(part.key, part)
            line.makes, line.runs = makes, math_ceil(made / makes - 1e-9)
            if subs then Lines(list, subs, line.runs, crafts, depth + 1, line) end
        end
    end
    return list
end

---------------------------------------------------------------- what is not there yet

-- By item, what the pick's plan does not have yet: { chars = on your other characters, craft = to craft itself, linked = your
-- other picks still make (links), vendor, ah = to buy there (top: up to), gone = in another pick's crafts, bought, yours = units of
-- yours in place of buying them }
local function Open(pick)
    local open = {}
    local function Of(key)
        local o = open[key]
        if not o then
            o = { chars = 0, craft = 0, linked = 0, vendor = 0, ah = 0, gone = 0, bought = 0, yours = 0 }
            open[key] = o
        end
        return o
    end
    local buys = FM.PickPurchases and FM.PickPurchases(pick)
    for _, e in ipairs(buys or EMPTY) do
        local o = Of(e.key)
        o.ah, o.vendor, o.top = o.ah + Int(e.ah), o.vendor + Int(e.vendor), e.top or o.top
        o.bought, o.yours = o.bought + Int(e.bought), o.yours + Int(e.yours)
    end
    for key, m in pairs(pick.mats) do
        if type(key) == "string" and type(m) == "table" then
            local o = Of(key)
            if not buys and not pick.planAt then o.ah, o.vendor, o.top = Int(m.ah), Int(m.vendor), m.top end -- (a plan without a time: as planned)
            if Int(m.craft) > 0 then o.craft = FM.CraftsLeft and FM.CraftsLeft(pick, key) or Int(m.craft) end
            local gone = FM.MissingUnits and FM.MissingUnits(pick, key)
            if gone then o.gone = math_max(0, gone.gone - gone.lost) end
            if Int(m.chars) > 0 then
                local now = FM.PickStockNow and FM.PickStockNow(pick, key, FM.PlanLinks())
                o.chars, o.charNames = now and Int(now.chars) or Int(m.chars), m.charNames
            end
        end
    end
    for _, l in ipairs(FM.LinksOf and FM.LinksOf(pick) or EMPTY) do
        if not l.stock and l.todo > 0 then
            local o = Of(l.key)
            o.linked, o.links = o.linked + l.todo, o.links or {}
            o.links[#o.links + 1] = l
        end
    end
    return open
end

-- The units a plan has over its need of a material: a recipe that makes two for one that needs three makes four
local function Spares(pick, parts)
    local supply, spare = {}, {}
    for key, m in pairs(pick.mats) do
        if type(m) == "table" then supply[key] = Int(m.stock) + Int(m.mail) + Int(m.chars) + Int(m.ah) + Int(m.vendor) + Int(m.craft) end
    end
    local lines = Lines({}, parts, Int(pick.matRuns), function(key)
        local m = pick.mats[key]
        return type(m) == "table" and Int(m.craft) or 0
    end, 0)
    for _, line in ipairs(lines) do
        if supply[line.key] then supply[line.key] = supply[line.key] - line.need end
    end
    for key, n in pairs(supply) do
        if n > 0 and type(pick.mats[key]) == "table" and Int(pick.mats[key].craft) > 0 then spare[key] = n end
    end
    return spare
end

-- A line takes its part of what is not there yet; last: all that is left of it
local function Give(line, o, last, spare)
    local want, sum = last and math_huge or line.need, 0
    for _, part in ipairs(PARTS) do
        local n = math_min(o[part], want)
        line[part], o[part] = n, o[part] - n
        want, sum = want - n, sum + n
    end
    line.top, line.links, line.charNames = o.top, line.linked > 0 and o.links or nil, o.charNames
    line.have = line.need - math_min(line.need, math_max(0, sum - (last and spare or 0)))
end

-- A craft pick's materials now, nil for a pick without any or one whose crafts are made:
-- { runs = its crafts left, left = the units they make, made = the units it made, now = the units it can make of what is
--   there (a crafted material that is not made yet is not there), whole = everything is there, lines = { ... } }, a line
-- { key, n = per craft of what takes it, need, have, depth = 0 for what its own craft takes, 1 and more under a crafted one,
--   enough = the crafts its units are enough for (depth 0), chars, craft, linked, vendor, ah = what is missing by where it comes
--   from (PARTS), top, links, makes and runs = of a crafted one its yield and crafts left, part = its line of the pick's row,
--   bought, yours = of the pick's whole purchase of the item }
function FM.PickMaterials(pick)
    if type(pick) ~= "table" or type(pick.mats) ~= "table" or FM.PickDone and FM.PickDone(pick) then return nil end
    local parts = PartsOf(pick)
    local runs = parts and (FM.PickRunsLeft and FM.PickRunsLeft(pick) or not pick.target and tonumber(pick.matRuns)) or 0
    if not runs or runs <= 0 then return nil end
    local open = Open(pick)
    local lines = Lines({}, parts, runs, function(key) return open[key] and open[key].craft or 0 end, 0)
    local spare, first = Spares(pick, parts), {}
    for i, line in ipairs(lines) do first[line.key] = first[line.key] or i end
    -- (the deepest lines miss first: what is there goes to the pick's own craft)
    for i = #lines, 1, -1 do
        local line = lines[i]
        local o = open[line.key]
        if o then
            Give(line, o, first[line.key] == i, spare[line.key] or 0)
            line.bought, line.yours = o.bought, o.yours
        else
            for _, part in ipairs(PARTS) do line[part] = 0 end
            line.have, line.bought, line.yours = line.need, 0, 0
        end
    end
    local crafts, whole = runs, true
    for _, line in ipairs(lines) do
        whole = whole and line.have >= line.need
        if line.depth == 0 and line.n > 0 then
            line.enough = line.have >= line.need and runs or math_min(runs, math_floor(line.have / line.n + 1e-9))
            crafts = math_min(crafts, line.enough)
        end
    end
    local made, _, left = FM.PickProgress(pick)
    local makes = math_max(1, tonumber(pick.makes) or 1)
    left = left or runs * makes
    return { runs = runs, left = left, made = made or 0, makes = makes, crafts = crafts, now = math_min(left, crafts * makes), whole = whole,
        lines = lines }
end

-- The units a pick has beyond those of yours it was planned with, by item: bought and crafted for it since, and still there
function FM.PickGotSince(pick)
    local got, now = {}, FM.PickMaterials(pick)
    for _, line in ipairs(now and now.lines or EMPTY) do got[line.key] = (got[line.key] or 0) + line.have end
    if pick.kind == "flip" then got[pick.key] = math_min(tonumber(pick.amount) or 0, FM.UnitsBought(pick, pick.key)) end
    local stock = type(pick.took) == "table" and type(pick.took.stock) == "table" and pick.took.stock or EMPTY
    for key, n in pairs(got) do
        n = n - (tonumber(stock[key]) or 0)
        got[key] = n > 0 and n or nil
    end
    return got
end

---------------------------------------------------------------- in words

-- The materials the plan crafts itself and still has to, the deepest first: { { key, n, line }, ... }
function FM.PickCraftsOpen(now)
    local list = {}
    for i = #now.lines, 1, -1 do
        local line = now.lines[i]
        if line.craft > 0 then list[#list + 1] = { key = line.key, n = line.craft, line = line } end
    end
    return list
end

-- The vendor a pick's purchase goes to: "Edna Mullby", "Trade District" (nil each when not known)
function FM.PickVendorOf(pick, key)
    local _, offer
    if FM.VendorUnit then _, offer = FM.VendorUnit(key, false) end
    local e = FM.VendorFor and FM.VendorFor(key, offer, pick.char)
    return e and e.npc, e and e.label
end

-- What is missing of all its materials, each with where it comes from: "9 Salt (Edna Mullby, Trade District)", "3 Heavy Hide
-- (AH)", "2 Refined Deeprock Salt (pick #1 makes them)", "20 Heavy Leather (on Bankalt)"
local function Missing(pick, now)
    local list, seen = {}, {}
    local function Add(n, key, where)
        if n > 0 then list[#list + 1] = string_format("%s %s (%s)", Count(n), Name(key), where) end
    end
    for _, line in ipairs(now.lines) do
        local s = seen[line.key]
        if not s then
            s = { key = line.key, vendor = 0, ah = 0, linked = 0, chars = 0, gone = 0 }
            seen[line.key], seen[#seen + 1] = s, s
        end
        for _, part in ipairs({ "vendor", "ah", "linked", "chars", "gone" }) do s[part] = s[part] + line[part] end
        s.links, s.charNames = s.links or line.links, s.charNames or line.charNames
    end
    for _, s in ipairs(seen) do
        if s.vendor > 0 then
            local npc, zone = FM.PickVendorOf(pick, s.key)
            Add(s.vendor, s.key, npc and npc .. (zone and ", " .. zone or "") or "a vendor")
        end
        Add(s.ah, s.key, "AH")
        local from = s.links and s.links[1].from
        Add(s.linked, s.key, from and string_format("pick #%d makes %s", from.rank or 0, s.linked == 1 and "it" or "them") or "you make them")
        Add(s.chars, s.key, "on " .. tostring(s.charNames or "another character"))
        Add(s.gone, s.key, "in another pick's crafts")
    end
    return list
end

local MOST = 3 -- the materials the first line names

-- The first line of a craft pick's tooltip (FRV-1211): "You can make 8 of 10 now. Missing: 9 Salt (Edna Mullby, Trade
-- District)", "You can make 8 of 10 now. Still to craft: 3 Cured Heavy Hide", "You have everything for 10."; nil when it has no
-- materials or its crafts are made. The second value: whether everything is there
function FM.PickCanMakeText(pick)
    local now = FM.PickMaterials(pick)
    if not now then return nil end
    local other = pick.char and pick.char ~= FM.PlayerName() and pick.char or nil
    local learn = pick.kind == "learn" -- (its recipe comes first)
    local rest = now.made > 0 and string_format("the %s left", Count(now.left)) or Count(now.left)
    if now.whole then
        return string_format("%s %s for %s.", other and other .. " has" or "You have", learn and "all materials" or "everything", rest), true
    end
    local text = string_format(learn and "%s the materials for %s of %s now." or "%s make %s of %s now.",
        learn and (other and other .. " has" or "You have") or other and other .. " can" or "You can", Count(now.now), rest)
    local list = Missing(pick, now)
    local label = "Missing: "
    if not list[1] then
        label = "Still to craft: "
        for i, c in ipairs(FM.PickCraftsOpen(now)) do list[i] = Count(c.n) .. " " .. Name(c.key) end
    end
    if not list[1] then return text, false end
    local more = #list - MOST
    return string_format("%s %s%s%s", text, label, table_concat(list, ", ", 1, math_min(#list, MOST)),
        more > 0 and string_format(" and %d more", more) or ""), false
end

-- What to do about a material that is not all there, by line: "craft 3", "buy 9 at Edna Mullby", "buy 3 up to 10s 0c", "pick #1
-- makes 2", "20 on Bankalt", then "enough for 8" when what is there is for fewer crafts than the plan makes; empty when it is
-- all there
function FM.PickLineTodo(pick, line, runs)
    local list = {}
    if line.have >= line.need and line.craft + line.ah + line.vendor + line.linked + line.chars <= 0 then return list end
    if line.chars > 0 then list[#list + 1] = string_format("%s on %s", Count(line.chars), tostring(line.charNames or "another character")) end
    if line.linked > 0 then
        local from = line.links and line.links[1].from
        list[#list + 1] = from and string_format("pick #%d makes %s", from.rank or 0, Count(line.linked)) or "you make " .. Count(line.linked)
    end
    if line.craft > 0 then list[#list + 1] = "craft " .. Count(line.craft) end
    if line.vendor > 0 then
        local npc = FM.PickVendorOf(pick, line.key)
        list[#list + 1] = string_format("buy %s at %s", Count(line.vendor), npc or "a vendor")
    end
    if line.ah > 0 then
        list[#list + 1] = string_format("buy %s%s", Count(line.ah), type(line.top) == "number" and " up to " .. (FM.MoneyShort or FM.FormatMoney)(line.top) or " on the AH")
    end
    if line.gone > 0 then list[#list + 1] = Count(line.gone) .. " went into another pick's crafts" end
    if line.enough and line.enough > 0 and line.enough < runs then list[#list + 1] = "enough for " .. Count(line.enough) end
    return list
end

-- The units of a pick's goal its materials are enough for: made already and what can be made of what is there. The amount never
-- falls under it (trade/PickCut.lua)
function FM.PickSureUnits(pick)
    local now = FM.PickMaterials(pick)
    local made = select(1, FM.PickProgress(pick)) or 0
    return made + (now and now.now or 0)
end

local _, FM = ...

-- Ctrl+click on a craft pick (FRV-647) and its row menu's "Add plan to queue" (FRV-651): its recipe goes into Forever
-- Craft Queue's queue with the crafts the plan has left of it, the crafted materials of its steps (bars, cured leather)
-- before it with theirs, and before those a pick that makes a material of it (FRV-722). Forever Craft Queue is optional:
-- this file uses only its ForeverCraftQueueAPI (its Api.lua).
-- Without it the menu has no such entry, the tooltip no hint, and the click says in one line what is missing.
--
-- No profession window is needed: a queue row is made from the recipe the Marketplace knows (its spell, materials and
-- profession), so several picks can be added one after another.
--
-- The count is always worked out whole and set, never added on top, so a second click changes nothing. A recipe can be
-- needed twice (two queued picks make the same cured leather, or a pick of the leather itself is queued too): its count is
-- the sum over the picks queued. A pick counts as queued while its recipe is in the queue and you added it this session, or
-- when no pick of the plan needs it as a material (so the row cannot be there for another pick's sake).
--
-- Ctrl+click on Learn (FRV-1306, FM.QueueRow): a Level up stretch with its crafts, a recipe of Recipes with the number of
-- items you type. Learned or not: Forever Craft Queue passes over a recipe until you learn it. What was asked for is kept
-- (R.queueAsked), so a recipe in two stretches of a route gets the sum, and a second click sets its stretch's number.

local ipairs = ipairs
local math_ceil = math.ceil
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local pairs = pairs
local pcall = pcall
local string_format = string.format
local table_concat = table.concat
local table_insert = table.insert
local table_remove = table.remove
local table_sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type

local API_VERSION = 1 -- the least version of ForeverCraftQueueAPI this file knows
local LEARN_VERSION = 2 -- the one that takes a recipe not learned yet (FRV-1306)
local TOO_OLD = "Forever Craft Queue is too old, update it"
local OFF = "Forever Craft Queue is off (/fcq on)"
local UNLEARNED = FM.COLOR.ORANGE .. "recipe not learned yet|r"
local TIMES = { nil, "two", "three", "four", "five" }
local QUEUE_ADDON = "ForeverCraftQueue"
local LEARN_PLACES = 2 -- the places to learn a recipe the queue names
local HINT_MATERIALS = 2 -- the crafted materials the tooltip's hint names
local added = {}      -- the picks added this session: item key -> true

-- Forever Craft Queue's API, nil without it
local function Queue()
    local api = _G.ForeverCraftQueueAPI
    if type(api) == "table" and type(api.version) == "number" and api.version >= API_VERSION
        and type(api.IsEnabled) == "function" and type(api.SetRecipe) == "function" and type(api.GetCount) == "function" then
        return api
    end
    return nil
end

-- Whether Forever Craft Queue is there to add to (switched off with /fcq off it still is)
function FM.CraftQueueLoaded()
    return Queue() ~= nil
end

-- Why there is no API: an older version without it, one that the AddOns list has off, or none
local function QueueMissing()
    local addons = C_AddOns
    if _G.ForeverCraftQueueAPI ~= nil or addons and addons.IsAddOnLoaded and addons.IsAddOnLoaded(QUEUE_ADDON) then
        return TOO_OLD
    end
    if addons and addons.DoesAddOnExist and addons.DoesAddOnExist(QUEUE_ADDON) then
        return "Forever Craft Queue is not enabled in the AddOns list"
    end
    return "Forever Craft Queue is not installed, get it on CurseForge"
end

-- The recipe the Marketplace crafts an item with
local function CraftOf(key)
    local sources = FM.sources or (FM.Sources and FM.Sources())
    return sources and sources.byKey and sources.byKey[key]
end

-- A recipe when it can be queued: one of this character's profession window, learned or not, else nil and why
local function Queueable(craft)
    if type(craft) ~= "table" then return nil, "its recipe is not known" end
    local other = FM.CraftOtherChar and FM.CraftOtherChar(craft)
    if other then return nil, string_format("%s %s it: log in on %s", other, craft.learned and "knows" or "can learn", other) end
    if craft.useItem then return nil, string_format("made by using your %s, no recipe to queue", craft.useName or "tool") end
    local api = not craft.learned and Queue()
    if api and api.version < LEARN_VERSION then return nil, TOO_OLD end
    if type(craft.spell) ~= "number" then
        return nil, "its recipe is not known yet: open " .. tostring(craft.profName or "the profession") .. " once"
    end
    if not FM.ProfSkillLine(craft.profName) then
        return nil, FM.DISPLAY_NAME .. " does not know the window of " .. tostring(craft.profName or "its profession")
    end
    return craft
end

local function RecipeOf(key)
    return Queueable(CraftOf(key))
end

-- The crafts a pick still makes (0: its target is made)
local function RunsLeft(pick)
    if FM.PickDone and FM.PickDone(pick) then return 0 end
    return math_max(0, tonumber((FM.PickRunsLeft(pick))) or 0)
end

-- The units of a material one craft of a recipe takes
local function PerCraft(craft, key)
    local n = 0
    for _, r in ipairs(type(craft) == "table" and craft.reagents or {}) do
        if r.key == key then n = n + (tonumber(r.n) or 0) end
    end
    return n
end

-- The picks of the plan shown that make something, in their order
local function CraftPicks()
    local list = {}
    for _, p in ipairs(type(FM.trade) == "table" and FM.trade.picks or {}) do
        if p.kind == "craft" or p.kind == "wait" or p.kind == "learn" then list[#list + 1] = p end
    end
    return list
end

-- The units of yours that what Learn's clicks asked for keeps of an item, and how many of them were crafted for it
local function KeptForList(list, key)
    local kept, made = 0, 0
    for _, e in ipairs(list) do
        local own, units = e.h[key] or 0, 0
        for _, c in ipairs(e.c and e.c[key] or {}) do units = units + c.n end
        kept, made = kept + own, made + math_min(own, units)
    end
    return kept, made
end

-- The units of an item crafted since a pick's plan that were crafted for what Learn's clicks asked for (e.c): no pick's
local function MadeForList(list, key, since)
    local units = 0
    for _, e in ipairs(list) do
        for _, c in ipairs(e.c and e.c[key] or {}) do
            -- (a plan made in between: only the crafts after it, up to that click)
            units = units + math_min(c.n, math_max(0, FM.CraftedSince(key, since) - FM.CraftedSince(key, c.t + 1)))
        end
    end
    return units
end

-- The units of a crafted material each pick still needs made: pick -> units. What its plan crafts of it, less what you
-- crafted of it since, shared among the picks in their order. A pick whose number you changed midway has a plan for the
-- crafts left only: there what its crafts left take beyond what you hold and what it gets elsewhere counts when that is more.
-- list: what Learn's clicks asked for. What was crafted for it and what it keeps of yours is not the picks' (FRV-1308), also
-- when a plan made since counts it as units you have: those are crafted again
local function MaterialLeft(key, picks, list)
    local left, crafted, held = {}, {}, nil
    local kept, again = KeptForList(list, key)
    if again > 0 and not RecipeOf(key) then again = 0 end
    for _, p in ipairs(picks) do
        local m = type(p.mats) == "table" and p.mats[key]
        local planned = type(m) == "table" and tonumber(m.craft) or 0
        local most = planned + (type(m) == "table" and math_min(tonumber(m.stock) or 0, again) or 0)
        local runs = most > 0 and RunsLeft(p) or 0
        if runs > 0 then
            local since = tonumber(p.planAt) or tonumber(p.since)
            local made = since and FM.CraftedSince and FM.CraftedSince(key, since, nil, nil, p.char) or 0
            if made > 0 and (not p.char or p.char == FM.PlayerName()) then made = made - MadeForList(list, key, since) end
            -- what the picks before it took of the crafts since its own plan
            for _, c in ipairs(crafted) do made = made - c end
            made = math_min(planned, math_max(0, made))
            crafted[#crafted + 1] = made
            held = held or math_max(0, (tonumber((FM.Owned and FM.Owned(key))) or 0) - kept)
            local need = runs * PerCraft(FM.sources and FM.sources.byKey and FM.sources.byKey[p.key], key)
            local own = math_min(held, need)
            held = held - own
            local short = need - own - (m.mail or 0) - (m.chars or 0) - (m.ah or 0) - (m.vendor or 0)
            local units = math_max(planned - made, math_min(most, short))
            if need > 0 then units = math_min(units, need) end
            left[p] = math_max(0, units)
        end
    end
    return left
end

---------------------------------------------------------------- what Learn's clicks asked for (FRV-1306)

-- r.queueAsked[character] = { list, from, picks }: what was asked for and is still queued.
--   list = the route's stretches by their skill, then the numbers you typed: { k = the item, s = its recipe, n = crafts left,
--     y = units one makes, a and b = the skill its stretch goes from and to (nil: a number you typed), m = { [material] = { n =
--     units left to craft on the way, y = units a craft takes } }, h = { [material] = units of yours it uses, those
--     crafted for it too }, c = { [material] = { { t, n }, ... } }, of those the units crafted for it: n found by the click at t }
--   from = { [item] = { t, c, p } }, what the list's numbers count from: c = the units of it crafted since t, p = the units
--     the queued picks had left of it. What was crafted after that is the picks' first, then the list's in its order
--   picks = { [item] = true }, the queued picks, which a /reload would forget
-- Every click settles it first (Settle), so a craft is never taken off twice.

-- The units of an item crafted since a time, each craft with what it makes for sure
local function CraftedUnits(key, since)
    local craft = CraftOf(key)
    return FM.CraftedSince and FM.CraftedSince(key, since, math_max(1, tonumber(craft and craft.makes) or 1)) or 0
end

-- What the queued picks have left of an item: the crafts of its own pick, the units they need of it as a material
local function PicksLeft(ctx, key)
    local own, units = 0, 0
    for _, p in ipairs(ctx.picks) do
        if p.key == key and ctx.queued[p] then own = own + RunsLeft(p) end
    end
    for p, n in pairs(MaterialLeft(key, ctx.picks, ctx.list)) do
        if ctx.queued[p] then units = units + n end
    end
    return own, units
end

-- The same in units
local function PicksUnits(ctx, key)
    local craft = CraftOf(key)
    local own, units = PicksLeft(ctx, key)
    return own * math_max(1, tonumber(craft and craft.makes) or 1) + units
end

-- What is left of the list: entry -> crafts, entry -> { [material] = units }; and entry -> { [material] = the units crafted }
local function AskedLeft(ctx)
    local runs, mats, crafted, spare = {}, {}, {}, {}
    -- takes up to so many units off what was crafted of an item since the last click and is no pick's
    local function Take(key, units)
        local from = ctx.from[key]
        if not spare[key] then
            local made = from and math_max(0, CraftedUnits(key, from.t) - from.c) or 0
            if made > 0 then made = math_max(0, made - math_max(0, from.p - PicksUnits(ctx, key))) end
            spare[key] = made
        end
        local done = math_min(units, spare[key])
        spare[key] = spare[key] - done
        return done
    end
    for _, e in ipairs(ctx.list) do
        runs[e] = math_ceil((e.n * e.y - Take(e.k, e.n * e.y)) / e.y - 1e-9)
    end
    for _, e in ipairs(ctx.list) do
        mats[e], crafted[e] = {}, {}
        for key, m in pairs(e.m) do
            local done = Take(key, m.n)
            crafted[e][key], mats[e][key] = done, math_min(m.n - done, runs[e] * m.y)
        end
    end
    return runs, mats, crafted
end

-- The list's numbers as they are now, and what they count from. An entry that is made, or whose recipe left the queue,
-- goes
local function Settle(ctx)
    local runs, mats, crafted = AskedLeft(ctx)
    local list, from, now = ctx.list, ctx.from, FM.Now()
    for i = #list, 1, -1 do
        local e = list[i]
        local left = runs[e]
        if left <= 0 or ctx.api.GetCount(e.s) == nil then
            table_remove(list, i)
        else
            for key, units in pairs(e.h) do e.h[key] = math_ceil(units * left / e.n - 1e-9) end
            for key, m in pairs(e.m) do
                m.n = mats[e][key]
                if crafted[e][key] > 0 then
                    e.c = e.c or {}
                    e.c[key] = e.c[key] or {}
                    table_insert(e.c[key], { t = now, n = crafted[e][key] })
                end
                -- what was crafted for the crafts left is yours now, and theirs
                local held = math_min((e.h[key] or 0) + crafted[e][key], left * m.y - m.n)
                e.h[key] = held > 0 and held or nil
                if m.n <= 0 then e.m[key] = nil end
            end
            e.n = left
        end
    end
    local used = {}
    for _, e in ipairs(list) do
        used[e.k] = true
        for key in pairs(e.m) do used[key] = true end
    end
    for key in pairs(from) do
        if not used[key] then from[key] = nil end
    end
    for key in pairs(used) do
        local f = from[key] or { t = now }
        f.c, f.p = CraftedUnits(key, f.t), PicksUnits(ctx, key)
        from[key] = f
    end
    for key in pairs(ctx.saved) do ctx.saved[key] = nil end
    for _, p in ipairs(list[1] and ctx.picks or {}) do
        if ctx.queued[p] and RunsLeft(p) > 0 then ctx.saved[p.key] = true end
    end
end

-- Which picks count as queued (the head of this file). pick: the one being queued now, nil for none
local function QueuedPicks(ctx, pick)
    local queued, material, learn = {}, {}, {}
    for _, p in ipairs(ctx.picks) do
        for key, m in pairs(type(p.mats) == "table" and p.mats or {}) do
            if type(m) == "table" and (tonumber(m.craft) or 0) > 0 then material[key] = true end
        end
    end
    -- (a row that is there for Learn's sake is no queued pick)
    for _, e in ipairs(ctx.list) do
        learn[e.k] = true
        for key in pairs(e.m) do learn[key] = true end
        -- (crafted already: a pick's plan that counts on those units has them crafted again)
        for key in pairs(e.c or {}) do learn[key] = true end
    end
    for _, p in ipairs(ctx.picks) do
        local c = p ~= pick and RecipeOf(p.key)
        local there = c and ctx.api.GetCount(c.spell) ~= nil
        -- its row was removed or is made: a later one for Learn's sake is not the pick's
        if c and not there then added[p.key], ctx.saved[p.key] = nil, nil end
        queued[p] = p == pick or there and (added[p.key] or ctx.saved[p.key] or not material[p.key] and not learn[p.key]) or false
    end
    return queued
end

-- Whether a saved entry is one of the list's
local function IsEntry(e)
    if type(e) ~= "table" or type(e.k) ~= "string" or type(e.s) ~= "number" or type(e.m) ~= "table" or type(e.h) ~= "table"
        or type(e.n) ~= "number" or e.n < 1 or type(e.y) ~= "number" or e.y < 1
        or (e.a ~= nil or e.b ~= nil) and (type(e.a) ~= "number" or type(e.b) ~= "number") then
        return false
    end
    for _, m in pairs(e.m) do
        if type(m) ~= "table" or type(m.n) ~= "number" or type(m.y) ~= "number" then return false end
    end
    for _, units in pairs(e.h) do
        if type(units) ~= "number" then return false end
    end
    return true
end

-- Drops what is broken of an entry's crafted units (none in an entry saved before 1.275.1)
local function CheckCrafted(e)
    if type(e.c) ~= "table" then e.c = nil end
    for key, list in pairs(e.c or {}) do
        local ok = type(list) == "table"
        for _, c in ipairs(ok and list or {}) do
            ok = ok and type(c) == "table" and type(c.t) == "number" and type(c.n) == "number"
        end
        if not ok then e.c[key] = nil end
    end
end

-- What a click works with: the queue's API, the plan's picks and which of them are queued, and what Learn's clicks asked
-- for, settled. pick: the one being queued now
local function Open(api, pick)
    local r = FM.R()
    local all = type(r) == "table" and r or {}
    if type(all.queueAsked) ~= "table" then all.queueAsked = {} end
    local me = FM.PlayerName()
    local saved = all.queueAsked[me]
    if type(saved) ~= "table" then saved = {} end
    for _, field in ipairs({ "list", "from", "picks" }) do
        if type(saved[field]) ~= "table" then saved[field] = {} end
    end
    all.queueAsked[me] = saved
    for i = #saved.list, 1, -1 do
        if IsEntry(saved.list[i]) then CheckCrafted(saved.list[i]) else table_remove(saved.list, i) end
    end
    for key, f in pairs(saved.from) do
        if type(f) ~= "table" or type(f.t) ~= "number" or type(f.c) ~= "number" or type(f.p) ~= "number" then saved.from[key] = nil end
    end
    local ctx = { api = api, picks = CraftPicks(), list = saved.list, from = saved.from, saved = saved.picks, me = me, all = all.queueAsked }
    ctx.queued = QueuedPicks(ctx)
    Settle(ctx)
    local there = pick == nil
    for _, p in ipairs(ctx.picks) do there = there or p == pick end
    if not there then ctx.picks[#ctx.picks + 1] = pick end -- (a sticky window's row of an earlier plan)
    ctx.queued = QueuedPicks(ctx, pick)
    return ctx
end

-- The end of a click: what the numbers count from now, nothing saved without a list
local function Close(ctx)
    Settle(ctx)
    if not ctx.list[1] then ctx.all[ctx.me] = nil end
end

-- The crafts asked for of a recipe, how many stretches of a route they are for and those of a typed number; the units the
-- list needs crafted of its item as a material
local function AskedOf(ctx, key, spell)
    local runs, stretches, typed, units = 0, 0, 0, 0
    for _, e in ipairs(ctx.list) do
        if e.s == spell then
            runs = runs + e.n
            if e.a then stretches = stretches + 1 else typed = typed + e.n end
        end
        units = units + (e.m[key] and e.m[key].n or 0)
    end
    return runs, stretches, typed, units
end

-- The units of yours that what was asked for before still uses, nil for none
local function AskedKept(ctx)
    local kept
    for _, e in ipairs(ctx.list) do
        for key, units in pairs(e.h) do
            kept = kept or {}
            kept[key] = (kept[key] or 0) + units
        end
    end
    return kept
end

-- The materials this character crafts itself for so many crafts, as a pick of them would: the entry's m and h. Returns why
-- nobody can tell now, only when one of the materials could be crafted
local function PlanMaterials(entry, craft, kept)
    local preview, why
    if FM.PickPreview then
        preview, why = FM.PickPreview(craft.key, craft.learned and "craft" or "learn", entry.n * entry.y, nil, nil,
            craft.char or FM.PlayerName(), kept)
    end
    local pick = preview and preview.pick
    if not pick then
        for _, r in ipairs(craft.reagents or {}) do
            local sub = RecipeOf(r.key)
            if sub and sub.learned then return why or "there is no plan" end
        end
        return nil
    end
    -- the crafts the preview is for can be fewer than asked: the others take all of their materials
    local more = entry.n - (tonumber(pick.matRuns) or entry.n)
    for key, m in pairs(type(pick.mats) == "table" and pick.mats or {}) do
        local per = PerCraft(craft, key)
        local units = type(m) == "table" and tonumber(m.craft) or 0
        if units > 0 and per > 0 then entry.m[key] = { n = math_max(1, units + per * more), y = per } end
        local held = type(m) == "table" and tonumber(m.stock) or 0
        if held > 0 then entry.h[key] = held end
    end
    return nil
end

-- An entry that replaces others takes over what was crafted for them, the units used already too; those you still have and
-- it does not use are free
local function TakeOver(entry, replaced)
    local all = {}
    for _, e in ipairs(replaced) do
        for key, list in pairs(e.c or {}) do
            all[key] = all[key] or {}
            for _, c in ipairs(list) do table_insert(all[key], { t = c.t, n = c.n }) end
        end
    end
    for key, list in pairs(all) do
        local _, held = KeptForList(replaced, key)
        local free = math_max(0, held - (entry.h[key] or 0))
        for i = #list, 1, -1 do
            local n = math_min(list[i].n, free)
            list[i].n, free = list[i].n - n, free - n
            if list[i].n <= 0 then table_remove(list, i) end
        end
        if list[1] then
            entry.c = entry.c or {}
            entry.c[key] = list
        end
    end
end

-- The crafts wanted of a recipe: what Learn's clicks asked for, the queued picks' own and what both need of it as a material
local function Wanted(ctx, key, craft)
    local own, _, _, units = AskedOf(ctx, key, craft.spell)
    local main = CraftOf(key)
    -- (another recipe of the same item: the picks and the materials go by the one the Marketplace crafts it with)
    if main and main.spell ~= craft.spell then return own end
    local picksOwn, picksUnits = PicksLeft(ctx, key)
    return own + picksOwn + math_ceil((units + picksUnits) / math_max(1, tonumber(craft.makes) or 1) - 1e-9)
end

-- The skill a recipe not learned yet needs and where to get it: by the way of its Level up stretch, else by the one its row
-- names and then the others, each from its nearest trainer or vendor (FM.LearnWays, FRV-1321: "Pattern on the AH or Trainer
-- Tom, Town")
local function LearnInfo(craft, way)
    local skill, places, seen = nil, {}, {}
    local row = not way and FM.LearnRowOf(craft.key, craft.other and craft.char or nil)
    local named = way and FM.LearnFrom(craft, way.route or {}) or row and (row.learnRoute or row.route)
    local routes = { named or nil }
    for _, route in ipairs(not way and FM.LearnWays(craft) or {}) do
        if route ~= named then routes[#routes + 1] = route end
    end
    for _, route in ipairs(routes) do
        local req = tonumber(way and way.req or route.req) or 0
        if req > 0 then skill = math_min(skill or req, req) end
        local text = (way and way.ah or route.kind == "ah") and "Pattern on the AH"
            or route.kind == "drop" and FM.UnpricedRouteText(craft, route) or route.where
        if type(text) == "string" then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s*%([%d%.]+, [%d%.]+%)$", ""):gsub("^%l", string.upper)
            if not seen[text] and #places < LEARN_PLACES then places[#places + 1] = text end
            seen[text] = true
        end
    end
    return skill, places[1] and table_concat(places, " or ") or nil
end
FM.CraftQueueLearn = LearnInfo -- for the tests

-- What the queue shows of a recipe; way: how its Level up stretch learns it
local function Info(key, craft, way)
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, value = pcall(C_Item.GetItemIconByID, FM.ItemIDFromKey(key))
        icon = ok and not FM.IsSecret(value) and value or nil
    end
    local reagents = {}
    for _, r in ipairs(craft.reagents or {}) do
        reagents[#reagents + 1] = { itemID = FM.ItemIDFromKey(r.key), need = tonumber(r.n), name = r.name or FM.GetName(r.key) }
    end
    local skill, where
    if not craft.learned then skill, where = LearnInfo(craft, way) end
    return { recipeID = craft.spell, name = craft.recipe or FM.GetName(key), icon = icon,
        skillLine = FM.ProfSkillLine(craft.profName), profession = craft.profName, reagents = reagents,
        learned = craft.learned and true or false, needSkill = skill, where = where }
end

-- Whether the pick can be added, else why not: the crafts left of it, its recipe
function FM.PickQueueable(pick)
    if type(pick) ~= "table" then return nil, "not a pick" end
    if pick.kind ~= "craft" and pick.kind ~= "wait" and pick.kind ~= "learn" then return nil, "not a craft pick" end
    if pick.char and pick.char ~= FM.PlayerName() then
        return nil, string_format("a pick of %s: log in on %s", pick.char, pick.char)
    end
    local craft, why = RecipeOf(pick.key)
    if not craft then return nil, why end
    return RunsLeft(pick), craft
end

-- The units the plan has left of a pick (its Amount less its progress)
local function UnitsLeft(pick, runs, craft)
    local _, _, left = FM.PickProgress(pick)
    return left or runs * (tonumber(craft.makes) or 1)
end

-- Why the pick's plan cannot go into the craft queue now (the menu's entry is greyed with it), else nil and the units it
-- would add
function FM.QueueBlocked(pick)
    local runs, craft = FM.PickQueueable(pick)
    if not runs then return craft end
    local api = Queue()
    if not api then return QueueMissing() end
    if not api.IsEnabled() then return OFF end
    if runs < 1 then
        return (FM.PickDone(pick) or FM.PickProgress(pick)) and "it is done: nothing left to craft" or "its plan crafts nothing"
    end
    return nil, UnitsLeft(pick, runs, craft)
end

-- The chat line of a row of the queue; notes: what stands in its brackets
local function Say(name, count, before, notes)
    local what = "Added to the craft queue"
    if before == count then
        what = "Already in the craft queue"
    elseif before then
        what = "Craft queue updated"
        table_insert(notes, 1, "was x" .. before)
    end
    FM.Print(string_format("%s: %s x%d%s", what, name, count, notes[1] and " (" .. table_concat(notes, ", ") .. ")" or ""))
end

-- The crafted materials of a recipe before its row (keys: their items), a chat line each
local function QueueMaterials(ctx, name, craft, keys)
    table_sort(keys)
    for _, key in ipairs(keys) do
        local sub, why = RecipeOf(key)
        if not sub then
            FM.Print(string_format("%s, which %s needs, is not queued: %s.", FM.GetName(key), name, why))
        else
            local crafts = Wanted(ctx, key, sub)
            if crafts > 0 then
                local ok, now, before = ctx.api.SetRecipe(Info(key, sub), crafts, craft.spell)
                if ok then Say(FM.GetName(key), now, before, { "for " .. name }) end
            end
        end
    end
end

-- Adds a pick's recipe to the craft queue, the crafted materials of its steps first, and before it the picks that still
-- make a material of it (FRV-722, trade/PickLinks.lua); true when it is queued. before: the recipe it is placed before
-- (such a pick's)
function FM.QueuePick(pick, beforeID)
    local name = type(pick) == "table" and type(pick.key) == "string" and FM.GetName(pick.key) or "this row"
    local function Fail(why)
        FM.PrintError(string_format("Failed to add %s to the craft queue: %s.", name, why))
        return false
    end
    -- (what the row is comes first: a flip has nothing to queue, with Forever Craft Queue or without)
    local runs, craft = FM.PickQueueable(pick)
    if not runs then return Fail(craft) end
    local api = Queue()
    if not api then return Fail(QueueMissing()) end
    if not api.IsEnabled() then return Fail(OFF) end
    if runs < 1 then
        if not (FM.PickDone(pick) or FM.PickProgress(pick)) then return Fail("its plan crafts nothing") end
        FM.Print(string_format("%s is done: nothing left to craft, the craft queue stays as it is.", name))
        return false
    end
    local ctx = Open(api, pick)
    -- the pick, then its materials, each placed before it
    local count = Wanted(ctx, pick.key, craft)
    local ok, now, before = api.SetRecipe(Info(pick.key, craft), count, beforeID)
    if not ok then return Fail("Forever Craft Queue did not take the recipe") end
    added[pick.key] = true
    local keys = {}
    for key, n in pairs(type(pick.mats) == "table" and pick.mats or {}) do
        if type(n) == "table" and ((tonumber(n.craft) or 0) > 0 or (MaterialLeft(key, ctx.picks, ctx.list)[pick] or 0) > 0) then
            keys[#keys + 1] = key
        end
    end
    QueueMaterials(ctx, name, craft, keys)
    local linked = {}
    for _, l in ipairs(FM.LinksOf and FM.LinksOf(pick) or {}) do
        if l.todo > 0 and l.from and not linked[l.from] then
            linked[l.from] = true
            local can, why = FM.PickQueueable(l.from)
            if can then
                FM.QueuePick(l.from, craft.spell)
            else
                FM.Print(string_format("%s of pick #%d, which %s needs, is not queued: %s.", FM.GetName(l.key), l.from.rank or 0, name, why))
            end
        end
    end
    local left = UnitsLeft(pick, runs, craft)
    local makes = tonumber(craft.makes) or 1
    local notes = { "plan " .. left }
    if makes > 1 then notes[2] = makes .. " per craft" end
    local learn = (AskedOf(ctx, pick.key, craft.spell))
    if learn > 0 then notes[#notes + 1] = learn .. " from Learn" end
    if count > runs + learn then notes[#notes + 1] = count - runs - learn .. " for other picks" end
    if not craft.learned then notes[#notes + 1] = UNLEARNED end
    Say(name, now, before, notes)
    Close(ctx)
    return true
end

---------------------------------------------------------------- Learn's rows (FRV-1306)

-- The recipe of a Learn row (a Level up stretch's, a row's of Recipes) when it can be queued now, else nil and why
local function RowRecipe(row, tab)
    local stretch = tab.levelUp and row.stretch or nil
    if stretch and stretch.rank then return nil, "it is a rank to train, not a recipe" end
    if stretch and not stretch.craft then
        return nil, string_format("no recipe from skill %d to %d", stretch.from or 0, stretch.to or 0)
    end
    if stretch and (row.crafts or 0) <= 0 then return nil, "no craft is left for it there" end
    local craft, why = Queueable(stretch and stretch.craft or row.craft)
    if not craft then return nil, why end
    local api = Queue()
    if not api then return nil, QueueMissing() end
    if not api.IsEnabled() then return nil, OFF end
    return craft
end

-- The list's order: the stretches as you level through them, then the numbers you typed
local function ByRoute(x, y)
    if (x.a or math_huge) ~= (y.a or math_huge) then return (x.a or math_huge) < (y.a or math_huge) end
    return x.s < y.s
end

-- Queues so many crafts of a Learn row's recipe, the materials you craft for them before it: true, or false and why.
-- stretch: the Level up stretch they are for; one that covers some of the same skill is replaced (the route starts at your
-- skill, so its first stretch moves on as you level). nil: a number you typed, which replaces the last one
local function QueueCrafts(craft, runs, stretch)
    local key = craft.key
    local name = FM.GetName(key)
    local ctx = Open(Queue())
    local list, before, replaced = ctx.list, {}, {}
    for i = #list, 1, -1 do
        local e = list[i]
        before[i] = e
        local same = not stretch and not e.a or stretch and e.a and e.a < stretch.to and stretch.from < e.b
        if e.s == craft.spell and same then replaced[#replaced + 1] = table_remove(list, i) end
    end
    local entry = { k = key, s = craft.spell, n = runs, y = math_max(1, tonumber(craft.makes) or 1),
        a = stretch and stretch.from, b = stretch and stretch.to, m = {}, h = {} }
    local unknown = PlanMaterials(entry, craft, AskedKept(ctx))
    TakeOver(entry, replaced)
    list[#list + 1] = entry
    table_sort(list, ByRoute)
    local count = Wanted(ctx, key, craft)
    local ok, now, was = ctx.api.SetRecipe(Info(key, craft, stretch and stretch.cand and stretch.cand.way), count)
    if not ok then
        for i = 1, math_max(#list, #before) do list[i] = before[i] end
        return false, "Forever Craft Queue did not take the recipe"
    end
    local keys = {}
    for material in pairs(entry.m) do keys[#keys + 1] = material end
    QueueMaterials(ctx, name, craft, keys)
    if unknown then FM.Print(string_format("The materials you could craft for %s are not queued: %s.", name, unknown)) end
    local notes, all, stretches, typed = {}, AskedOf(ctx, key, craft.spell)
    if stretches > 1 then notes[1] = (TIMES[stretches] or stretches) .. " stretches of the route" end
    if stretches > 0 and typed > 0 then notes[#notes + 1] = typed .. " from Recipes" end
    if entry.y > 1 then notes[#notes + 1] = entry.y .. " per craft" end
    if count > all then notes[#notes + 1] = count - all .. " for other rows" end
    if not craft.learned then notes[#notes + 1] = UNLEARNED end
    Say(name, now, was, notes)
    Close(ctx)
    return true
end

-- Ctrl+click on Learn: a Level up stretch goes into the craft queue with its crafts, a recipe of Recipes asks how many items
-- to make first (ui/sniper/Amount.lua)
function FM.QueueRow(row, tab)
    local function Fail(why)
        FM.PrintError(string_format("Failed to add %s to the craft queue: %s.", row.key and FM.GetName(row.key) or "this stretch", why))
    end
    local craft, why = RowRecipe(row, tab)
    if not craft then return Fail(why) end
    if tab.levelUp then
        local ok, notWhy = QueueCrafts(craft, math_max(1, math_ceil(row.crafts - 1e-6)), row.stretch)
        if not ok then Fail(notWhy) end
        return
    end
    FM.QueueAskItems(craft.key, function(n)
        -- (the window can stay open while you change something)
        local now, notWhy = RowRecipe(row, tab)
        if not now then return false, notWhy end
        return QueueCrafts(now, math_ceil(n / math_max(1, tonumber(now.makes) or 1)))
    end)
end

-- That click's tooltip hint, nil when it would queue nothing or does something else
function FM.QueueRowHint(row, tab)
    if not RowRecipe(row, tab) then return nil end
    return FM.GuideHint("row.queue", tab.levelUp and string_format("add %s %s to the craft queue",
        FM.FormatCount(FM.LevelUpAmount(row)), tostring(FM.GetName(row.key))) or nil, row, tab)
end

-- The pick's tooltip hint, nil when the click would queue nothing or Forever Craft Queue is not there (FRV-651)
function FM.QueueHint(pick)
    if not Queue() then return nil end
    local runs, craft = FM.PickQueueable(pick)
    if not runs or runs < 1 then return nil end
    -- (its crafted materials go before it: named here, so their number is no surprise, FRV-1213)
    local list = {}
    for _, c in ipairs(FM.PickCraftsOpen(FM.PickMaterials(pick) or { lines = {} })) do
        list[#list + 1] = FM.FormatCount(c.n) .. " " .. tostring(FM.GetName(c.key))
    end
    if #list > HINT_MATERIALS then list = { list[1], string_format("%d more materials", #list - 1) } end
    list[#list + 1] = FM.FormatCount(UnitsLeft(pick, runs, craft)) .. " " .. tostring(FM.GetName(pick.key))
    return FM.GuideHint("pick.queue", string_format("add %s to the craft queue", #list == 1 and list[1]
        or table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]))
end

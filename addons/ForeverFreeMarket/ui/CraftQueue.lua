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

local ipairs = ipairs
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local pairs = pairs
local pcall = pcall
local string_format = string.format
local tonumber = tonumber
local tostring = tostring
local type = type

local API_VERSION = 1 -- the least version of ForeverCraftQueueAPI this file knows
local QUEUE_ADDON = "ForeverCraftQueue"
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
        return "Forever Craft Queue is too old, update it"
    end
    if addons and addons.DoesAddOnExist and addons.DoesAddOnExist(QUEUE_ADDON) then
        return "Forever Craft Queue is not enabled in the AddOns list"
    end
    return "Forever Craft Queue is not installed, get it on CurseForge"
end

-- A recipe that can be queued: the craft of an item by this character's profession window, or nil and why
local function RecipeOf(key)
    local sources = FM.sources or (FM.Sources and FM.Sources())
    local craft = sources and sources.byKey and sources.byKey[key]
    if type(craft) ~= "table" then return nil, "its recipe is not known" end
    local other = FM.CraftOtherChar and FM.CraftOtherChar(craft)
    if other then return nil, string_format("%s %s it: log in on %s", other, craft.learned and "knows" or "can learn", other) end
    if craft.useItem then return nil, string_format("made by using your %s, no recipe to queue", craft.useName or "tool") end
    if not craft.learned then return nil, "you don't know this recipe yet" end
    if type(craft.spell) ~= "number" then
        return nil, "its recipe is not known yet: open " .. tostring(craft.profName or "the profession") .. " once"
    end
    if not FM.ProfSkillLine(craft.profName) then
        return nil, FM.DISPLAY_NAME .. " does not know the window of " .. tostring(craft.profName or "its profession")
    end
    return craft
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

-- The units of a crafted material each pick still needs made: pick -> units. What its plan crafts of it, less what you
-- crafted of it since, shared among the picks in their order. A pick whose number you changed midway has a plan for the
-- crafts left only: there what its crafts left take beyond what you hold and what it gets elsewhere counts when that is more
local function MaterialLeft(key, picks)
    local left, crafted, held = {}, {}, nil
    for _, p in ipairs(picks) do
        local m = type(p.mats) == "table" and p.mats[key]
        local planned = type(m) == "table" and tonumber(m.craft) or 0
        local runs = planned > 0 and RunsLeft(p) or 0
        if runs > 0 then
            local since = tonumber(p.planAt) or tonumber(p.since)
            local made = since and FM.CraftedSince and FM.CraftedSince(key, since, nil, nil, p.char) or 0
            -- what the picks before it took of the crafts since its own plan
            for _, c in ipairs(crafted) do made = made - c end
            made = math_min(planned, math_max(0, made))
            crafted[#crafted + 1] = made
            held = held or tonumber((FM.Owned and FM.Owned(key))) or 0
            local need = runs * PerCraft(FM.sources and FM.sources.byKey and FM.sources.byKey[p.key], key)
            local own = math_min(held, need)
            held = held - own
            local short = need - own - (m.mail or 0) - (m.chars or 0) - (m.ah or 0) - (m.vendor or 0)
            local units = math_max(planned - made, math_min(planned, short))
            if need > 0 then units = math_min(units, need) end
            left[p] = math_max(0, units)
        end
    end
    return left
end

-- The crafts of a recipe the queued picks want: a pick's own and what they need of it as a material
local function Wanted(key, craft, picks, queued)
    local own, units = 0, 0
    for _, p in ipairs(picks) do
        if p.key == key and queued[p] then own = own + RunsLeft(p) end
    end
    for p, n in pairs(MaterialLeft(key, picks)) do
        if queued[p] then units = units + n end
    end
    return own + math_ceil(units / math_max(1, tonumber(craft.makes) or 1) - 1e-9)
end

-- What the queue shows of a recipe
local function Info(key, craft)
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, value = pcall(C_Item.GetItemIconByID, FM.ItemIDFromKey(key))
        icon = ok and not FM.IsSecret(value) and value or nil
    end
    local reagents = {}
    for _, r in ipairs(craft.reagents or {}) do
        reagents[#reagents + 1] = { itemID = FM.ItemIDFromKey(r.key), need = tonumber(r.n), name = r.name or FM.GetName(r.key) }
    end
    return { recipeID = craft.spell, name = craft.recipe or FM.GetName(key), icon = icon,
        skillLine = FM.ProfSkillLine(craft.profName), profession = craft.profName, reagents = reagents }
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
    if not api.IsEnabled() then return "Forever Craft Queue is off (/fcq on)" end
    if runs < 1 then
        return (FM.PickDone(pick) or FM.PickProgress(pick)) and "it is done: nothing left to craft" or "its plan crafts nothing"
    end
    return nil, UnitsLeft(pick, runs, craft)
end

local function Say(name, count, before, note)
    if before == count then
        FM.Print(string_format("Already in the craft queue: %s x%d (%s)", name, count, note))
    elseif before then
        FM.Print(string_format("Craft queue updated: %s x%d (was x%d, %s)", name, count, before, note))
    else
        FM.Print(string_format("Added to the craft queue: %s x%d (%s)", name, count, note))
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
    if not api.IsEnabled() then return Fail("Forever Craft Queue is off (/fcq on)") end
    if runs < 1 then
        if not (FM.PickDone(pick) or FM.PickProgress(pick)) then return Fail("its plan crafts nothing") end
        FM.Print(string_format("%s is done: nothing left to craft, the craft queue stays as it is.", name))
        return false
    end
    local picks, queued, material = CraftPicks(), {}, {}
    local there = false
    for _, p in ipairs(picks) do
        there = there or p == pick
        for key, m in pairs(type(p.mats) == "table" and p.mats or {}) do
            if type(m) == "table" and (tonumber(m.craft) or 0) > 0 then material[key] = true end
        end
    end
    if not there then picks[#picks + 1] = pick end -- (a sticky window's row of an earlier plan)
    for _, p in ipairs(picks) do
        local c = p ~= pick and RecipeOf(p.key)
        queued[p] = p == pick or c and api.GetCount(c.spell) ~= nil and (added[p.key] or not material[p.key]) or false
    end
    -- the pick, then its materials, each placed before it
    local count = Wanted(pick.key, craft, picks, queued)
    local ok, now, before = api.SetRecipe(Info(pick.key, craft), count, beforeID)
    if not ok then return Fail("Forever Craft Queue did not take the recipe") end
    added[pick.key] = true
    local keys = {}
    for key, n in pairs(type(pick.mats) == "table" and pick.mats or {}) do
        if type(n) == "table" and (tonumber(n.craft) or 0) > 0 then keys[#keys + 1] = key end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local sub, why = RecipeOf(key)
        if not sub then
            FM.Print(string_format("%s, which %s needs, is not queued: %s.", FM.GetName(key), name, why))
        else
            local crafts = Wanted(key, sub, picks, queued)
            if crafts > 0 then
                local subOk, subNow, subBefore = api.SetRecipe(Info(key, sub), crafts, craft.spell)
                if subOk then Say(FM.GetName(key), subNow, subBefore, "for " .. name) end
            end
        end
    end
    local asked = {}
    for _, l in ipairs(FM.LinksOf and FM.LinksOf(pick) or {}) do
        if l.todo > 0 and l.from and not asked[l.from] then
            asked[l.from] = true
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
    local note = "plan " .. left .. (makes > 1 and string_format(", %d per craft", makes) or "")
    if count > runs then note = string_format("%s, %d for other picks", note, count - runs) end
    Say(name, now, before, note)
    return true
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

local _, FM = ...

-- FM.BuildSources: every recipe of your characters and every vendor offer in one table (FM.sources), with the recipes only
-- a pattern or your profession window tells of
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local string_find = string.find
local string_match = string.match

local PROFESSIONS, ProfessionOf, Known, List, CharData = TS.PROFESSIONS, TS.ProfessionOf, TS.Known, TS.List, TS.CharData
local CraftsSeen, patternCache, PatternSpell = TS.CraftsSeen, TS.patternCache, TS.PatternSpell
local RecipeOfSpell, SameRecipe, ByRecipe, DataRecipe = TS.RecipeOfSpell, TS.SameRecipe, TS.ByRecipe, TS.DataRecipe
local UseRecipe, ItemCached = TS.UseRecipe, TS.ItemCached
local SPECS, SpecState = TS.SPECS, TS.SpecState
local ReadContacts, RoutesFor, PatternKeys, PatternReq = TS.ReadContacts, TS.RoutesFor, TS.PatternKeys, TS.PatternReq
local PatternLevel, PatternSpec, RecipeSpecOf = TS.PatternLevel, TS.PatternSpec, TS.RecipeSpecOf
local PatternTeacher = TS.PatternTeacher

---------------------------------------------------------------- recipes only a pattern tells of (FRV-199)
-- ForeverArtisan lists the recipes its profession window showed; on Forever that window leaves out some recipes still
-- to learn (Turtle Scale Gloves, sold by Pratt McGrubben and Jangdor Swiftstrider, is in no list, learned or not), so
-- the vendor routes ReadContacts found for them had no craft. Such a recipe is built from its pattern's tooltip lines:
-- the ones ForeverArtisan_Contacts saved at a vendor you opened, else the client's tooltip of a pattern item QuestieDB
-- names (trade/QuestieVendors.lua). The lines name the made item ("Use: Teaches you how to craft X.") and, on the line
-- after it, the materials ("Thick Leather (6), Turtle Scale (8), Heavy Silken Thread"); items are found by name among
-- the market's names and ForeverArtisan's materials, and a name not found = no recipe. One made item per craft: the
-- lines do not say more. A recipe nothing teaches (no trainer, no vendor you opened, no pattern on the AH) gets the
-- vendors QuestieDB names for its pattern, friendly to your faction: "not visited yet", no price until you open them

-- item name -> key: the market's names (a plain item ID before a key with a suffix) and ForeverArtisan's materials
local function NameIndex(charRecipes)
    local index = {}
    for key, name in pairs(FM.R().names or {}) do
        if type(name) == "string" and type(key) == "string" then
            local old = index[name]
            if not old or (not string_find(old, "^%d+$") and string_find(key, "^%d+$")) then index[name] = key end
        end
    end
    for _, entry in ipairs(charRecipes) do
        for _, r in pairs(entry.data.recipes) do
            for _, g in ipairs(type(r) == "table" and List(r.reagents) or {}) do
                local name = g.name
                if g.id and type(name) == "string" and not name:find("^item:") and not index[name] then index[name] = tostring(g.id) end
            end
        end
    end
    return index
end

-- The made item's name and the materials ({ name, n }) of a pattern's lines; nil when they do not say
local function PatternLines(lines)
    for i, text in ipairs(lines) do
        local product = type(text) == "string" and not FM.IsSecret(text) and string_match(text, "^Use: Teaches you how to %a+ (.-)%.?$")
        if product then
            product = product:gsub("^an? ", "")
            local mats = lines[i + 1]
            if type(mats) ~= "string" or FM.IsSecret(mats) or mats == "" or string_find(mats, "^Requires ") then return nil end
            local list = {}
            for part in string.gmatch(mats .. ",", "%s*(.-)%s*,") do
                local name, n = string_match(part, "^(.-)%s*%((%d+)%)$")
                if not name then name, n = part, 1 end
                if name == "" then return nil end
                list[#list + 1] = { name = name, n = tonumber(n) }
            end
            return product, list
        end
    end
    return nil
end

-- A recipe from its pattern's lines, shaped like ForeverArtisan's (the same loop takes both); nil when a name is unknown
local function PatternRecipe(lines, index)
    local product, mats = PatternLines(lines)
    local itemKey = product and index[product]
    if not itemKey then return nil end
    local reagents = {}
    for i, m in ipairs(mats) do
        local key = index[m.name]
        if not key then return nil end
        reagents[i] = { id = key, n = m.n, name = m.name }
    end
    return { itemId = itemKey, learned = false, reagents = reagents, makes = 1, fromPattern = true }
end

-- The client's tooltip lines of a pattern item; nil while the client has not loaded it (asked for then, and the answer
-- kept: FM.AwaitAnswer), and nil for good after three tries (an item QuestieDB has that this game does not: another game
-- version's)
local tooltipTries, tooltipLines = {}, {}
local function LinesCame(id)
    local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
    if ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1] then
        local lines = {}
        for i, line in ipairs(data.lines) do lines[i] = type(line) == "table" and line.leftText or "" end
        -- a tooltip of an item still loading has no Teaches line yet: try again
        if PatternLines(lines) then
            tooltipLines[id] = lines
            return true
        end
    end
    return nil
end
local function TooltipLines(id)
    if tooltipLines[id] then return tooltipLines[id] end -- a pattern's lines do not change
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) or (tooltipTries[id] or 0) >= 3 then return nil end
    if LinesCame(id) then return tooltipLines[id] end
    tooltipTries[id] = (tooltipTries[id] or 0) + 1
    FM.AwaitAnswer(id, LinesCame)
    FM.LoadItemData(id)
    return nil
end

-- Whether the client's tooltip of a pattern item says you know its recipe now ("Already known", the client's
-- ITEM_SPELL_KNOWN), read live every time (review round 1 of PR 80): a recipe built from its pattern is never learned in
-- ForeverArtisan's sense, and the lines it was built from (Contacts', or the tooltip kept by TooltipLines) may be from
-- before you learned it, so until ForeverArtisan lists it the pattern's own tooltip tells. true: it says so; false:
-- the tooltip is loaded (it has its "Teaches you how to" line) and does not; nil: the client has not loaded the item
-- yet (FRV-208: then no line says either, and until 1.55 that read as "not known"): it is asked for, and the recipes
-- are built again when it arrives (awaitedItems, trade/sources/Changes.lua); three requests at most per item (an item of another game
-- version never loads). Known(): trade/sources/Patterns.lua
local knownAsked, awaitedItems = {}, {}
local function KnownNow(id)
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    id = tonumber(id)
    if not (api and id) then return false end
    local ok, data = pcall(api, id)
    local lines = {}
    if ok and type(data) == "table" and type(data.lines) == "table" then
        for i, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) == "string" and not FM.IsSecret(text) then
                if string_find(text, Known(), 1, true) then return true end
                lines[i] = text
            else
                lines[i] = ""
            end
        end
    end
    -- loaded: its English "Teaches you how to" line, or in any language the client holds the item's data (FRV-458)
    if PatternLines(lines) or (lines[1] and ItemCached(id)) then return false end
    if (knownAsked[id] or 0) < 3 then
        knownAsked[id] = (knownAsked[id] or 0) + 1
        awaitedItems[id] = true
        FM.LoadItemData(id)
    end
    return nil
end

-- Recipes learned this session (NEW_RECIPE_LEARNED: its spell's name -> its recipe ID): a recipe built from its pattern
-- of that name is known at once, whatever the pattern's tooltip says yet (FRV-208)
local learnedNow = {}

-- Recipes your profession window lists as learned that ForeverArtisan does not (FRV-208, after the first in-game test):
-- Forever's window shows only the recipes you know (Blizzard_ProfessionsTemplates, Camelot: SetShowUnlearned(false)),
-- so a recipe built from its pattern is known when the window lists its name, whichever item taught it (the client has
-- two recipes named Turtle Scale Gloves: 10509 from pattern 8385, the one vendors sell, and 439118 from 217271; the
-- tooltip of the one you did not use never says "Already known"). Per character, saved (R.windowRecipes[char] =
-- { [name] = recipeID }), so a /reload keeps them; nil while there is none (create: make the table). key: another
-- character's (FRV-12: its recipes while you are logged in on this one), never made
local function WindowRecipes(create, key)
    local r = FM.realm or (FM.R and FM.R())
    if type(r) ~= "table" then return nil end
    if key then
        local list = type(r.windowRecipes) == "table" and r.windowRecipes[key]
        return type(list) == "table" and list or nil
    end
    if type(r.windowRecipes) ~= "table" then
        if not create then return nil end
        r.windowRecipes = {}
    end
    local me = FM.PlayerName()
    if type(r.windowRecipes[me]) ~= "table" then
        if not create then return nil end
        r.windowRecipes[me] = {}
    end
    return r.windowRecipes[me]
end

-- The recipes of your profession windows that no list has (FRV-638: ForeverArtisan reads neither Skinning's Camp Chair
-- nor Fishing's Fish Bowl nor Herbalism's Incense Candle, and a recipe newer than the lists is in none of them either), per
-- character, saved: R.windowCrafts[char] = { [name] = { id = recipeID, item, makes, line (the profession's skill line),
-- prof (its name), reagents = { "key:n", ... } } }, from the window's schematic when it listed them as learned (ReadWindow).
-- They are learned crafts like any other; what only the client's tables know of a recipe (skill-up bands, its pattern)
-- they go without. key: the character's, nil: the logged-in one's
function FM.WindowCrafts(key)
    local r = FM.realm or (FM.R and FM.R())
    local all = type(r) == "table" and r.windowCrafts
    local list = type(all) == "table" and all[key or FM.PlayerName()]
    return type(list) == "table" and list or nil
end

-- The crafts of a profession the logged-in character has unlearned leave that list, for every character that reads it: the
-- client's profession list names the skill lines it has (GetProfessions, every index it returns; GetProfessionInfo: skill
-- line seventh, as FM.GatherSkill reads them). A craft whose line it once named (listed, saved) and names no longer goes.
-- Nothing goes while the list cannot be read: an error, a value that cannot be read, no profession in it before one was
-- seen this session (a login still loading)
do
    local seen = false
    local function Lines(ok, ...)
        if not ok then return nil end
        local lines, n = {}, 0
        for i = 1, select("#", ...) do
            local index = select(i, ...)
            if FM.IsSecret(index) then return nil end
            if type(index) == "number" then
                local okInfo, _, _, _, _, _, _, line = pcall(GetProfessionInfo, index)
                if not okInfo or FM.IsSecret(line) or type(line) ~= "number" then return nil end
                lines[line], n = true, n + 1
            end
        end
        return lines, n
    end

    function FM.DropWindowCrafts()
        local mine = FM.WindowCrafts()
        if not (mine and GetProfessions and GetProfessionInfo) then return end
        local lines, n = Lines(pcall(GetProfessions))
        if not lines or (n == 0 and not seen) then return end
        seen = true
        for name, w in pairs(mine) do
            if type(w) == "table" and lines[w.line] then
                w.listed = true
            elseif type(w) == "table" and w.listed then
                mine[name] = nil
            end
        end
    end
end

-- The professions Forever Free Market has no recipes of, by their skill line (GetBaseProfessionInfo's professionID):
-- their names as the crafts of their windows show them (another one: the name the window gave)
FM.WINDOW_PROFS = { [182] = { "Herbalism", "Herb" }, [393] = { "Skinning", "Skin" }, [356] = { "Fishing", "Fish" } }

-- Those crafts by skill line, each recipe shaped like ForeverArtisan's: { [line] = { prof = name, recipes = { [name] = r } } }
function FM.WindowCraftLists(key)
    local out = {}
    for name, w in pairs(FM.WindowCrafts(key) or {}) do
        if type(w) == "table" and type(w.item) == "string" and type(w.line) == "number" and type(w.reagents) == "table" then
            local reagents = {}
            for _, text in ipairs(w.reagents) do
                local id, n = string_match(tostring(text), "^(%d+):(%d+)$")
                if id then reagents[#reagents + 1] = { id = id, n = tonumber(n) } end
            end
            local list = out[w.line] or { prof = w.prof, recipes = {} }
            out[w.line] = list
            list.recipes[name] = { id = w.id, itemId = w.item, name = name, makes = w.makes, reagents = reagents, learned = true }
        end
    end
    return out
end

-- Where a pattern drops, in one line (FRV-535; drops: { list, more }, trade/QuestieVendors.lua): "drops from Gilnid (The
-- Deadmines)", "drops from A and B", "drops from A, B and 12 more"; "quest: Costly Menace (Alterac Mountains)" for a
-- quest's reward, both joined by "; or ". A mob with a chance (FRV-799) says it: "drops from Gilnid (The Deadmines, 1 in
-- 25 kills)", "drops from A (1 in 25 kills) and B". bare: the mobs and objects without "drops from" (Picks' reason)
function FM.DropText(drops, bare)
    local mobs, quests = {}, {}
    for _, s in ipairs(drops.list) do
        local into = s.kind == "quest" and quests or mobs
        into[#into + 1] = s
    end
    -- the sources that are only counted are more mobs and objects, unless only quests are listed
    local more = drops.more or 0
    local function Named(s, zone)
        local chance = s.chance and FM.DropChanceText(s.chance)
        local about = zone and chance and (zone .. ", " .. chance) or zone or chance
        return s.name .. (about and (" (" .. about .. ")") or "")
    end
    local function Names(list, others)
        local n = #list + others
        if n == 1 then return Named(list[1], list[1].zone) end
        if n == 2 and list[2] then return Named(list[1]) .. " and " .. Named(list[2]) end
        if not list[2] then return string.format("%s and %d more", Named(list[1]), n - 1) end
        return string.format("%s, %s and %d more", Named(list[1]), Named(list[2]), n - 2)
    end
    local parts = {}
    if mobs[1] then parts[1] = (bare and "" or "drops from ") .. Names(mobs, more) end
    if quests[1] then parts[#parts + 1] = "quest: " .. Names(quests, mobs[1] and 0 or more) end
    return table.concat(parts, "; or ")
end

-- Learn's text of where a way to learn is: its own, or for a pattern that only drops the sources with other players'
-- counts (FRV-799, FM.DropSources; read while the row is drawn, so the setting counts at once)
function FM.RouteWhere(route)
    local sources = route.kind == "drop" and FM.DropSources and FM.DropSources(route)
    if not sources or sources == route.sources then return route.where end
    return FM.DropText(sources)
end

-- A trainer's recipe of a trainer not opened yet (FRV-534) is one of vanilla's spells: under this ID
FM.TRAINER_SPELL_BELOW = 100000

-- The ways to learn a recipe that only QuestieDB knows (e: its entry of FM.QuestiePatterns), without a price: the
-- vendors friendly to your faction of its pattern ("not visited yet"), else the one way "drop" with the mobs, objects and
-- quests its pattern comes from (FRV-535: sources = { list, more }, where = their text; npc, mapID, x and y the first
-- one's, for Track; patterns = its pattern items, for FM.DropSources). The skill and level of the first pattern item the client's data or tooltip knows (else an
-- estimate, FM.EstimateLearnSkill, as for a pattern on the AH: no pick takes an estimate). spell, grayAt: the recipe's
-- spell ID and gray point, product the item it makes, for the estimate. opened: the vendors you opened, which sell only what
-- they showed (FRV-1321)
local function UnvisitedRoutes(e, profName, spell, grayAt, product, opened)
    local req, est, key
    for _, id in ipairs(e.ids) do
        req = PatternReq(tostring(id), profName)
        if req then
            key = tostring(id)
            break
        end
    end
    if not req and FM.EstimateLearnSkill then
        req = FM.EstimateLearnSkill(spell, grayAt, product)
        est = req and true or nil
    end
    if not req then return nil end
    local level = key and PatternLevel(key) or nil
    local spec = key and PatternSpec(key) or nil
    local list = {}
    for _, npcId in ipairs(e.vendors) do
        local v = not opened[npcId] and FM.QuestieVendor and FM.QuestieVendor(npcId)
        if v then
            list[#list + 1] = { kind = "vendor", unvisited = true, req = req, est = est or nil, where = v.where, npc = v.npc,
                id = npcId, mapID = v.mapID, x = v.x, y = v.y, zone = v.zone, level = level, spec = spec or nil, pattern = key }
        end
    end
    if not list[1] and e.drops then
        local first = e.drops.list[1]
        list[1] = { kind = "drop", req = req, est = est or nil, sources = e.drops, where = FM.DropText(e.drops),
            npc = first.name, mapID = first.mapID, x = first.x, y = first.y, zone = first.zone, level = level,
            spec = spec or nil, pattern = key, patterns = e.ids }
    end
    return list[1] and list or nil
end

-- ForeverArtisan's own record of a character (FRV-12): ForeverArtisanSettings.account.chars under the same key as its
-- profession entries (name, class, level, faction, trades = { ["first aid"] = skill, ... }); not a documented format,
-- read as defensively as the profession databases. Of two entries (the old realm key and "Name--GUIDPART") the one
-- seen last; nil without one. who: another character (FM.CraftCharacters), nil for the logged-in one
local function AccountChar(who)
    local s = _G.ForeverArtisanSettings
    local chars = type(s) == "table" and type(s.account) == "table" and s.account.chars
    if type(chars) ~= "table" then return nil end
    who = who or { first = FM.PlayerFirstName(), guid = FM.PlayerGUID and FM.PlayerGUID() }
    local best
    for _, e in ipairs(FM.ArtisanEntries({ chars = chars }, who)) do
        if not best or (tonumber(e.seen) or 0) > (tonumber(best.seen) or 0) then best = e end
    end
    return best
end

-- Whether ForeverArtisan's record of a character says it has a profession (its skill in trades, by lower-case name)
local function HasTrade(account, profName)
    local trades = type(account) == "table" and account.trades
    local skill = type(trades) == "table" and tonumber(trades[string.lower(profName)]) or nil
    return skill ~= nil and skill > 0
end

-- The product's price to learn a recipe for the choice between characters (FRV-12): its cheapest way open at the
-- character's skill with a price (a trainer, a vendor); a pattern on the AH is priced later (trade/calc/), so here
-- it counts as no price. It chooses a character, never the NPC it goes to (FM.LearnWays, trade/Places.lua)
local function LearnPrice(craft)
    local best = math.huge
    for _, route in ipairs(craft.learn or {}) do
        if type(route.price) == "number" and route.price < best then best = route.price end
    end
    return best
end

-- The keys of a table, in the order of pairs
local function Names(t)
    local names = {}
    for name in pairs(t) do names[#names + 1] = name end
    return names
end

-- The characters' crafts (perChar: Build) as one row per product
local function OnePerProduct(chars, perChar)
    -- one row per product (FRV-12): the characters in their order (the logged-in one first, then the latest seen), a
    -- learned recipe over one to learn, among recipes to learn the cheapest; the first one keeps a tie
    local byKey, byChar = {}, {}
    for _, c in ipairs(chars) do
        local own = perChar[c.key]
        if own then
            byChar[c.key] = own.byKey
            for _, craft in ipairs(own.crafts) do
                local old = byKey[craft.key]
                if not old or (craft.learned and not old.learned)
                    or (not craft.learned and not old.learned and LearnPrice(craft) < LearnPrice(old)) then
                    byKey[craft.key] = craft
                end
            end
        end
    end
    local crafts = {}
    for _, c in ipairs(chars) do
        for _, craft in ipairs(perChar[c.key] and perChar[c.key].crafts or {}) do
            if byKey[craft.key] == craft then crafts[#crafts + 1] = craft end
        end
    end
    -- every character's own craft of a product (FRV-622), where more than one has it
    local variants = {}
    for _, c in ipairs(chars) do
        local own = perChar[c.key]
        for _, list in ipairs(own and { own.crafts, own.laterList } or {}) do
            for _, craft in ipairs(list) do
                -- (a recipe for a higher skill of a product the same character has another recipe of: the first counts)
                if not (craft.later and own.byKey[craft.key]) then
                    local all = variants[craft.key] or {}
                    variants[craft.key] = all
                    all[#all + 1] = craft
                end
            end
        end
    end
    for key, all in pairs(variants) do
        if #all < 2 then variants[key] = nil end
    end
    -- a product one of your characters can already make (or learn now) needs no recipe for later; of the recipes for
    -- later the first character's
    local later, laterSeen, laterByChar = {}, {}, {}
    for _, c in ipairs(chars) do
        -- each character's own recipes for a higher skill, for its Level up route (FRV-539, trade/Leveling.lua)
        laterByChar[c.key] = perChar[c.key] and perChar[c.key].laterList or nil
        for _, craft in ipairs(perChar[c.key] and perChar[c.key].laterList or {}) do
            if not byKey[craft.key] and not laterSeen[craft.key] then
                laterSeen[craft.key] = true
                later[#later + 1] = craft
            end
        end
    end
    return { crafts = crafts, byKey = byKey, byChar = byChar, later = later, laterByChar = laterByChar, variants = variants }
end

-- Builds FM.sources = { crafts = {...}, byKey, byChar, later, laterByChar, vendors = {key -> {best, offers}}, profs = {...}, multi,
-- unread }.
-- FRV-12: the recipes of every character FM.CraftCharacters names (the logged-in one, and your other characters of
-- this realm and faction while "Count my other characters" is on), each read on its own: its skill and skill cap, its
-- specializations, the recipes its window listed (R.windowRecipes); a craft carries its character (char, charName,
-- charClass, other, charLevel, scanned: when ForeverArtisan last read that character's recipes). One row per product:
-- the logged-in character when it knows the recipe, else another character that knows it (the latest seen first),
-- else the one that can learn it cheapest (the logged-in one at the same price). byChar[key] = that character's own crafts by product (its materials are crafted from its
-- own recipes, trade/calc/). variants[key] = every character's own craft of a product that more than one of them
-- has, in the characters' order, the recipes for a higher skill too (FRV-622: trade/calc/ prices each, the character
-- dropdown and the filters choose, trade/Crafters.lua). profs: one entry per character and profession (value: the
-- profession dropdown's, its short name); unread: professions ForeverArtisan knows a character has but whose recipes it never read (the window never opened on it)
-- pause: called between two recipes and between the parts of the work, where it may wait for the next frame (FM.BuildSources).
-- ForeverArtisan writes its lists meanwhile, so a loop that pauses goes over the names they had (Names)
local function Build(pause)
    local me = FM.PlayerName()
    local chars = FM.CraftCharacters and FM.CraftCharacters() or { { key = me, name = me, current = true } }
    local others = FM.OtherCharsOn and FM.OtherCharsOn() or false -- whether chars holds them (FM.WhoCrafts)
    local mySpecs = FM.SettledSpecs()
    local charRecipes, profs, profNames, unread = {}, {}, {}, {}
    for _, c in ipairs(chars) do
        local account = AccountChar(c.who)
        if c.current then FM.DropWindowCrafts() end
        local window = FM.WindowCraftLists(not c.current and c.key or nil) -- the recipes only its windows list (FRV-638)
        -- another character's level as it last saved it, else ForeverArtisan's
        if not c.current and not c.level and account then c.level = tonumber(account.level) end
        for _, prof in ipairs(PROFESSIONS) do
            local data = CharData(_G[prof.db], c.who)
            local trade = HasTrade(account, prof.name)
            -- Mining's recipes from the client's data, with what the character knows (FRV-537, trade/Mining.lua);
            -- another character whose skill ForeverArtisan knows but whose smelts were never saved: not read yet
            if prof.smelts then
                trade = trade or (not c.current and data and (tonumber(data.skill) or 0) > 0) or false
                data = FM.MiningData and FM.MiningData(c, data, WindowRecipes(false, not c.current and c.key or nil),
                    c.current and learnedNow or nil) or nil
            end
            if data and type(data.recipes) == "table" and (data.skill or 0) > 0 then
                profNames[prof.name] = true
                charRecipes[#charRecipes + 1] = { c = c, prof = prof, data = data, window = window[prof.line] }
                window[prof.line] = nil
                profs[#profs + 1] = { name = prof.name, short = prof.short, skill = data.skill, max = data.skillMax,
                    char = c.key, class = c.class, current = c.current or nil, value = prof.short }
            elseif trade then
                unread[#unread + 1] = { char = c.key, class = c.class, current = c.current or nil, prof = prof.name }
            end
        end
        -- a profession no list has recipes of: its window's alone, under no entry of the profession dropdown (there is
        -- nothing to learn or to level there)
        for line, list in pairs(window) do
            local own = FM.WINDOW_PROFS[line]
            local name = own and own[1] or (type(list.prof) == "string" and list.prof) or "?"
            charRecipes[#charRecipes + 1] = { c = c, prof = { name = name, short = own and own[2] or name, line = line },
                data = { recipes = {} }, window = list }
        end
        pause()
    end
    -- ForeverArtisan's names of the recipe spells (FRV-458): a pattern's recipe is named by them, so it is found under
    -- the name ForeverArtisan keys the recipe by (its recipes' key, in the client's language)
    local artisan = {}
    for _, entry in ipairs(charRecipes) do
        for recipeName, r in pairs(entry.data.recipes) do
            if type(r) == "table" and type(r.id) == "number" and type(recipeName) == "string" and not artisan[r.id] then
                artisan[r.id] = recipeName
            end
        end
    end
    patternCache.artisan = artisan
    pause()
    local index -- item names to keys (NameIndex), made when a pattern's lines or a vendor's cost are read
    local function KeyOfName(name)
        index = index or NameIndex(charRecipes)
        return index[name]
    end
    local vendors, contactRoutes, opened, met = ReadContacts(profNames, KeyOfName, pause)
    pause()
    local routesByChar = {} -- each character's ways to learn (RoutesFor)
    local patterns = PatternKeys()
    pause()
    -- the patterns vendors sell (FRV-199) or something drops (FRV-535), from QuestieDB: nil while it is read, false
    -- without it. By recipe (FRV-458):
    -- [profession] = { bySpell, byName }, an entry of a spell named as ForeverArtisan names it (read with ByRecipe)
    local qdb = FM.QuestiePatterns and FM.QuestiePatterns() or nil
    local sold = {}
    for profName, list in pairs(type(qdb) == "table" and qdb or {}) do
        local t = { bySpell = {}, byName = {} }
        for rkey, e in pairs(list) do
            local name = rkey
            if type(rkey) == "number" then
                t.bySpell[rkey] = e
                name = RecipeOfSpell(rkey) or e.name
            end
            if name then t.byName[name] = e end
        end
        sold[profName] = t
        pause()
    end
    local function SoldSpell(e) return e.spell end

    -- the crafting stations of each character (FRV-362): ForeverArtisan lists a station as a recipe of its profession
    -- (FM.IsCampRecipe), learned or not: [char key][name] = { name, key, prof, learned, skill }, learned when its
    -- window or this session's NEW_RECIPE_LEARNED says so too (a learned one wins over another profession's)
    local stationsOf = {}
    for _, entry in ipairs(charRecipes) do
        local c, data = entry.c, entry.data
        local own = stationsOf[c.key] or {}
        stationsOf[c.key] = own
        local windowKnown = WindowRecipes(false, not c.current and c.key or nil) or {}
        for recipeName, r in pairs(data.recipes) do
            if type(r) == "table" and FM.IsCampRecipe(r) then
                local name = type(r.name) == "string" and r.name or recipeName
                local learned = (r.learned or windowKnown[name] or (c.current and learnedNow[name])) and true or false
                if not own[name] or (learned and not own[name].learned) then
                    -- spell: its recipe's, which its Blueprint teaches (FRV-458, BlueprintKey)
                    own[name] = { name = name, key = tostring(r.itemId), prof = entry.prof.name, learned = learned,
                        skill = tonumber(data.skill) or 0, spell = type(r.id) == "number" and r.id or nil }
                end
            end
        end
        pause()
    end

    -- each character's crafts on their own: [key] = { crafts, byKey, laterList, laterByKey }
    local perChar = {}
    for _, entry in ipairs(charRecipes) do
        local c, prof, data = entry.c, entry.prof, entry.data
        local own = perChar[c.key]
        if not own then
            own = { crafts = {}, byKey = {}, laterList = {}, laterByKey = {} }
            perChar[c.key] = own
        end
        local crafts, byKey, laterList, laterByKey = own.crafts, own.byKey, own.laterList, own.laterByKey
        -- the ways to learn without the patterns a vendor showed this character as "Already known" (FRV-354)
        local first = c.current and FM.PlayerFirstName() or (c.who and c.who.first) or c.name
        routesByChar[c.key] = routesByChar[c.key] or RoutesFor(contactRoutes, first)
        local routes = routesByChar[c.key]
        -- a smelt's trainer names it by its bar, or only the skill is known (FRV-537, trade/Mining.lua)
        if prof.smelts and FM.MiningRoutes then routes = FM.MiningRoutes(routes, data) end
        -- its specializations: the logged-in character's read now, another's as it last saved them (nil: not known yet,
        -- every recipe of a specialization then waits for one, as for a character without one)
        local charSpecs = c.specs
        if c.current then charSpecs = mySpecs end
        -- learned by its profession window's list (another character's as saved while it was logged in)
        local windowKnown = WindowRecipes(false, not c.current and c.key or nil) or {}
        local cap = data.skillMax or data.skill or 0
        -- One row per product: the learned recipe wins over a second way to make it, then a recipe with a way to learn it
        -- over one whose pattern only drops (FRV-535: Essence of Earth has two transmutes), of two learned ones the one
        -- without a recipe cooldown (FRV-556: Smelt Gold over Transmute: Iron to Gold), else the first one stays
        local function Keep(list, by, craft)
            local old = by[craft.key]
            if old then
                if old.learned then
                    if not (craft.learned and FM.RecipeCooldownData and FM.RecipeCooldownData(old.spell)
                        and not FM.RecipeCooldownData(craft.spell)) then return end
                elseif not (craft.learned or (old.drop and not craft.drop)) then
                    return
                end
                for i, other in ipairs(list) do
                    if other == old then table.remove(list, i) break end
                end
            end
            list[#list + 1] = craft
            by[craft.key] = craft
        end
        -- One recipe of a profession: ForeverArtisan's, or one built from its pattern (FRV-199), shaped alike
        local function Consider(recipeName, r)
            local product = type(r) == "table" and r.itemId and tostring(r.itemId)
            -- learned: its list says so, or your profession window or this session's NEW_RECIPE_LEARNED names its spell
            -- (FRV-638: until 1.169 those two counted only for a recipe ForeverArtisan does not list at all)
            local isLearned = product and (r.learned or (type(r.id) == "number"
                and (windowKnown[recipeName] == r.id or (c.current and learnedNow[recipeName] == r.id)))) and true or false
            -- its ways to learn of its name that teach its spell (FRV-458), none of the other faction's vendors
            -- (FRV-898); its pattern on the AH
            local mine = {}
            for _, route in ipairs(product and routes[recipeName] or {}) do
                if not route.otherSide and SameRecipe(r, route.spell) then mine[#mine + 1] = route end
            end
            local patternKey = product and ByRecipe(patterns, recipeName, r, PatternSpell) or nil
            -- nothing teaches it: the vendors of its pattern QuestieDB names, "not visited yet" (FRV-199), else what
            -- drops its pattern (FRV-535)
            local unvisited = product and not isLearned and not mine[1] and not patternKey and sold[prof.name]
                and ByRecipe(sold[prof.name], recipeName, r, SoldSpell)
            unvisited = unvisited and UnvisitedRoutes(unvisited, prof.name, r.id, r.grayAt, product, opened) or nil
            -- nor a vendor: a trainer's recipe of a trainer you have not opened yet (FRV-534), a vanilla spell (under
            -- FM.TRAINER_SPELL_BELOW) that no pattern item teaches; its skill estimated, no price until you open one.
            -- Forever's own trainer recipes (spells from 1,200,000) cannot be told from leftovers of another game
            -- version: they show once their trainer was opened
            if product and not isLearned and not mine[1] and not patternKey and not unvisited and type(r.id) == "number"
                and r.id < FM.TRAINER_SPELL_BELOW and not PatternTeacher(r.id) then
                local req = FM.EstimateLearnSkill and FM.EstimateLearnSkill(r.id, r.grayAt, product)
                if req then
                    unvisited = { { kind = "trainer", unvisited = true, req = req, est = true, prof = prof.name,
                        where = (string_find(prof.name, "^[AEIOU]") and "an " or "a ") .. prof.name .. " trainer" } }
                end
            end
            -- a recipe of a specialization the character can no longer choose is gone (FRV-110, FRV-536); a learned one
            -- always stays
            local spec = product and not isLearned and SPECS.profs[prof.name]
                and (RecipeSpecOf(r, recipeName, routes, patternKey) or (unvisited and unvisited[1].spec)) or nil
            local specState = spec and SpecState(charSpecs, spec)
            if specState == "lost" then product = nil end
            if product then
                local learned = isLearned
                -- every known way to learn it (learnAll), and those open up to the character's skill cap (learn)
                local learn, learnAll
                if not learned then
                    learn, learnAll = {}, {}
                    for _, route in ipairs(mine) do learnAll[#learnAll + 1] = route end
                    if patternKey then
                        -- the client's data or the tooltip knows the skill; without them, an estimate from where the
                        -- recipe turns yellow and gray (FRV-359: never above the profession's 300)
                        local req = PatternReq(patternKey, prof.name)
                        local est = false
                        if not req and FM.EstimateLearnSkill then
                            req = FM.EstimateLearnSkill(r.id, r.grayAt, product)
                            est = req and true or false
                        end
                        if req then
                            learnAll[#learnAll + 1] = { kind = "ah", key = patternKey, req = req, est = est,
                                level = PatternLevel(patternKey) }
                        end
                    end
                    for _, route in ipairs(unvisited or {}) do learnAll[#learnAll + 1] = route end
                    for _, route in ipairs(learnAll) do
                        if (route.req or 0) <= cap then learn[#learn + 1] = route end
                    end
                end
                local later = not learned and #learn == 0 and #learnAll > 0 -- only at a higher skill
                local drop = learnAll and learnAll[1] and learnAll[1].kind == "drop" or nil -- its pattern only drops
                if learned or #learn > 0 or later then
                    local reagents = {}
                    for _, g in ipairs(List(r.reagents)) do
                        if g.id then
                            local name = g.name
                            if type(name) ~= "string" or name:find("^item:") then name = nil end
                            reagents[#reagents + 1] = { key = tostring(g.id), n = g.n or 1, name = name }
                        end
                    end
                    if #reagents > 0 then
                        -- its tools by name, of them the crafting stations of the character (FRV-362) and the tool
                        -- the client's data names by its items (FRV-522, FM.CraftRequirements)
                        local names = {}
                        for _, tool in ipairs(List(r.tools)) do
                            if type(tool) == "table" and type(tool.name) == "string" then names[#names + 1] = tool.name end
                        end
                        local tools, stations, toolItems, places = FM.CraftRequirements(r.id, names, stationsOf[c.key])
                        -- a use craft's tool is its item (FRV-544)
                        if r.useItem then toolItems = { [names[1]] = { r.useItem } } end
                        local craft = {
                            key = product, recipe = r.name or recipeName, prof = prof.short, profName = prof.name, tools = tools,
                            stations = stations[1] and stations or nil,
                            -- { [tool name] = items } of the tools the client's data names by their items (FRV-522,
                            -- FRV-532), { [tool name] = place } of a spell focus that stands in one place (FRV-532)
                            toolItems = toolItems, focusPlaces = places,
                            makes = (type(r.makes) == "number" and r.makes > 0) and r.makes or 1,
                            -- color and scanSkill: the color the profession window showed and at which skill (FRV-291)
                            learned = learned, color = r.color, scanSkill = r.scanSkill, grayAt = r.grayAt, learn = learn,
                            learnAll = learnAll,
                            spell = type(r.id) == "number" and r.id or nil, -- the recipe ID is its spell ID
                            reagents = reagents, skillNow = data.skill, later = later or nil,
                            skillCap = tonumber(data.skillMax), -- where its character's rank ends (FRV-1335)
                            made = CraftsSeen(data, recipeName), -- crafts ForeverArtisan counted (trade/Basis.lua)
                            -- the specialization it needs, and specNeed while that choice is open (FRV-110)
                            spec = spec, specNeed = specState == "open" and spec or nil,
                            fromPattern = r.fromPattern, -- built from its pattern's lines (FRV-199)
                            -- made by using this item (FRV-544: a Salt Shaker), never in the profession window; its name
                            useItem = r.useItem and tostring(r.useItem) or nil, useName = r.useItem and names[1] or nil,
                            drop = drop, -- its one way to learn is the kind "drop" (FRV-535)
                            -- a Camping recipe (FRV-454): it makes a crafting station, its Blueprint teaches it
                            camping = FM.IsCampRecipe(r) or nil,
                            -- whose recipe (FRV-12): the character's key, name, class; other = not the logged-in one,
                            -- its level as last saved and when ForeverArtisan read its recipes
                            char = c.key, charName = c.name, charClass = c.class, other = not c.current or nil,
                            charLevel = not c.current and c.level or nil,
                            scanned = not c.current and tonumber(data.scanned) or nil
                        }
                        -- Master Chef (FRV-412): a Cooking craft makes more on average by the rank of the recipe's
                        -- character (FM.CraftYield); makes stays the sure, whole number
                        if prof.name == "Cooking" and FM.MasterChefRank then
                            local chef = FM.MasterChefRank(c.key, c.current)
                            if type(chef) == "number" and chef > 0 then
                                craft.yield, craft.chefRank = FM.MasterChefYield(craft.makes, chef), chef
                            end
                        end
                        if later then
                            -- over the cap of its character's rank: a row of Learn and Craft, no pick but "Level for"
                            Keep(laterList, laterByKey, craft)
                        else
                            Keep(crafts, byKey, craft)
                        end
                    end
                end
            end
        end
        for _, recipeName in ipairs(Names(data.recipes)) do
            Consider(recipeName, data.recipes[recipeName])
            pause()
        end
        -- the recipes ForeverArtisan does not list (FRV-199): from a vendor you opened, else from a pattern QuestieDB
        -- names; by the client's data of the spell it teaches (FRV-458, DataRecipe), else from its lines (a vendor's
        -- saved ones, the client's tooltip of a QuestieDB one) in English
        local extra = {}
        for recipeName, list in pairs(routes) do
            if not data.recipes[recipeName] then
                for _, route in ipairs(list) do
                    if not extra[recipeName] and route.kind == "vendor" and route.prof == prof.name then
                        extra[recipeName] = route.spell and DataRecipe(route.spell) or nil
                        if not extra[recipeName] and route.lines then
                            KeyOfName("")
                            extra[recipeName] = PatternRecipe(route.lines, index)
                        end
                    end
                end
            end
        end
        for recipeName, e in pairs(sold[prof.name] and sold[prof.name].byName or {}) do
            if not data.recipes[recipeName] and not extra[recipeName] and not routes[recipeName] then
                extra[recipeName] = e.spell and DataRecipe(e.spell) or nil
                for _, id in ipairs(e.ids) do
                    local lines = not extra[recipeName] and TooltipLines(id)
                    if lines then
                        index = index or NameIndex(charRecipes)
                        extra[recipeName] = PatternRecipe(lines, index)
                    end
                end
                pause()
            end
        end
        for recipeName, r in pairs(extra) do
            -- learned since its lines were read: learned this session, your profession window lists it as learned, or
            -- the live tooltip of any of its pattern items says so, the one a vendor you opened sells and every one
            -- QuestieDB names (review rounds 1 and 2 of PR 80: an item of another game version can teach another
            -- spell, its tooltip then never says it). Another character's: only what its window listed (FRV-12: this
            -- session and the client's tooltips are the logged-in character's)
            local recipeID = (c.current and learnedNow[recipeName]) or windowKnown[recipeName]
            local known = recipeID ~= nil
            if c.current then
                for _, route in ipairs(routes[recipeName] or {}) do
                    if not known and route.pattern and KnownNow(route.pattern) == true then known = true end
                end
                local e = sold[prof.name] and ByRecipe(sold[prof.name], recipeName, r, SoldSpell)
                for _, id in ipairs(not known and e and e.ids or {}) do
                    if not known and KnownNow(id) == true then known = true end
                end
            end
            -- a recipe you know is a learned craft, made from the same lines (FRV-208: until 1.55 it was left out, so
            -- it could never be crafted or picked); one you do not know yet stays a recipe to learn with its vendors
            if known then
                r.learned = true
                -- learned this session or listed by the window: its recipe ID (its spell, for Ctrl+click and the cast
                -- time) is the one you know
                if type(recipeID) == "number" then r.id = recipeID end
            end
            Consider(recipeName, r)
            pause()
        end
        -- the learned recipes no list has, as their window showed them (FRV-638); one a list has by now stays the list's
        -- (Keep: the learned craft already there wins)
        for recipeName, r in pairs(entry.window and entry.window.recipes or {}) do Consider(recipeName, r) end
        -- the crafts made by using an item (FRV-544), for a character whose skill lets it use the item
        for id, d in pairs(FM.USE_CRAFTS or {}) do
            if d.line == prof.line and (tonumber(data.skill) or 0) >= d.skill then
                local r = UseRecipe(id, d)
                Consider(r.name, r)
            end
        end
    end

    pause()
    local out = OnePerProduct(chars, perChar)
    out.met, out.others = met, others -- met: the trainers you opened (FRV-1321)
    out.vendors, out.opened, out.profs, out.unread, out.me, out.specs = vendors, opened, profs, unread, me, mySpecs
    return out
end

local dropped = 0 -- how often the sources were dropped (FM.ForgetSources)
local BUILD_TRIES = 3
local function Through() end

-- Builds FM.sources and returns them. pause (FM.PieceBreak, inside FM.InPieces alone; FRV-867): the work may take several
-- frames. FM.sources stays as it is until they are done; what they are made of changed meanwhile (they were dropped, a skill
-- rose): from the start again, the last of BUILD_TRIES in one go, so they are never made of two states. Without it, for
-- whoever needs them at once, they are there when it returns
function FM.BuildSources(pause)
    for try = 1, BUILD_TRIES do
        -- skillSig: the skills these sources were built with (FRV-291: a skill-up builds them again,
        -- trade/sources/Changes.lua)
        local of, skills, waited = dropped, FM.SkillSignature(), false
        local built = Build(pause and try < BUILD_TRIES and function() waited = pause() or waited end or Through)
        if not waited or dropped == of and FM.SkillSignature() == skills then
            built.built, built.skillSig = FM.Now(), skills
            FM.sources = built
            return built
        end
    end
end

-- The sources are out of date: whoever needs them next builds them. They are built again in the background, so that is
-- seldom a click or a tooltip (FRV-867; not the first ones of a session: a pass or the first reading of what you hold makes
-- those). A pass that runs builds its own, a fight, a scan and an import have their frames for themselves: it waits for them
local REBUILD_HOLD = 1 -- seconds until it looks again
local coming = false
function FM.ForgetSources()
    local had = FM.sources ~= nil
    FM.sources = nil
    dropped = dropped + 1
    if coming or not had then return end
    coming = true
    local function Goes()
        if FM.sources then
            coming = false
            return false
        end
        if FM.TradeBusy and FM.TradeBusy() or FM.BackgroundHeld and FM.BackgroundHeld() then return REBUILD_HOLD end
        return true
    end
    FM.InPieces(function() FM.BuildSources(FM.PieceBreak) end, Goes, function() coming = false end)
end

function FM.Sources()
    return FM.sources or FM.BuildSources()
end

-- Why no recipe is known (the empty text of Craft and Learn, FRV-27; FRV-420): "artisan" while none of ForeverArtisan's
-- profession modules of the professions read (PROFESSIONS) is loaded (none of their saved tables exists); nil while one
-- of them has read recipes of this character, or it has Mining (FRV-537: its recipes come from the client's data);
-- "none" while this character has none of them (ForeverArtisan's entries of it and its account record name no skill in
-- them: its professions are ones Forever Free Market has no recipes of); else "window": a profession of them has a skill
-- and no recipe read (ForeverArtisan makes the entry at login, with an empty recipe list until the window is opened),
-- or ForeverArtisan holds no entry of this character yet. Neither of the two while its windows gave crafts of their own
-- (FM.WindowCrafts, FRV-638)
function FM.RecipesMissing()
    local any, entry, known = false, false, false
    local account = AccountChar()
    for _, prof in ipairs(PROFESSIONS) do
        local db = _G[prof.db]
        if type(db) == "table" then any = true end
        local data = CharData(db)
        -- Mining's recipes come from the client's data (FRV-537): a miner has them without any window
        if prof.smelts and FM.MiningData and FM.MiningData({ current = true }, data) then return nil end
        local skill = data and tonumber(data.skill) or 0
        if skill > 0 and type(data.recipes) == "table" and next(data.recipes) ~= nil then return nil end
        if data then entry = true end
        if skill > 0 or HasTrade(account, prof.name) then known = true end
    end
    if not any then return "artisan" end
    if next(FM.WindowCrafts() or {}) ~= nil then return nil end
    if entry and not known then return "none" end
    return "window"
end

-- What Craft, Learn and Picks (a plan without picks, FRV-417) say for each reason of FM.RecipesMissing; the professions
-- named from PROFESSIONS, A to Z (FRV-420)
do
    local names = {}
    for i, prof in ipairs(PROFESSIONS) do names[i] = prof.name end
    table.sort(names)
    local read = table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    FM.RECIPES_MISSING_TEXT = {
        artisan = "No recipes: none of ForeverArtisan's profession modules is loaded. Install or enable the ForeverArtisan_<Profession> AddOn of each profession you have (for example ForeverArtisan_Tailoring). Forever Free Market reads "
            .. read .. ".",
        window = "No recipes known on this character yet. Forever Free Market reads " .. read
            .. ": open the window of each one you have once, so ForeverArtisan reads its recipes.",
        none = "No recipes: this character has none of the professions Forever Free Market reads (" .. read
            .. "). Open the window of each other profession it has once: what it can craft there counts too.",
    }
end

-- What ForeverArtisan's Trade Contacts and your own merchant readings know (FRV-424: the texts that tell a new player
-- to open trainers and vendors once): { contacts = ForeverArtisan_Contacts is loaded (its saved table exists),
-- trainers = a trainer of the professions read that serves your faction was seen (one of its skills needs one of them,
-- read as ReadContacts reads skillReq: Trade Contacts keep class trainers as kind "trainer" too, review round 1 of PR 174), vendors = a
-- vendor's goods were seen (Trade Contacts, or R.vendorSeen) }
function FM.VisitsKnown()
    local db = _G.ForeverArtisanContactsDB
    local entries = type(db) == "table" and db.entries
    local trainers, vendors = false, false
    for _, entry in pairs(type(entries) == "table" and entries or {}) do
        if type(entry) == "table" then
            if entry.kind == "trainer" and not trainers and not (FM.OtherSides and FM.OtherSides(entry)) then
                for _, skill in ipairs(List(entry.skills)) do
                    -- in the client's language too (FRV-433)
                    local prof = type(skill) == "table" and string_match(tostring(skill.skillReq or ""), "^(.-)%s+%d+$")
                    if prof and ProfessionOf(prof) then
                        trainers = true
                        break
                    end
                end
            elseif entry.kind == "vendor" then
                vendors = true
            end
            if trainers and vendors then break end
        end
    end
    if not vendors then
        local r = FM.R()
        vendors = (r and type(r.vendorSeen) == "table" and next(r.vendorSeen) ~= nil) and true or false
    end
    return { contacts = type(db) == "table", trainers = trainers, vendors = vendors }
end

-- Handed on to the files after this one
TS.knownAsked, TS.awaitedItems, TS.KnownNow, TS.learnedNow = knownAsked, awaitedItems, KnownNow, learnedNow
TS.WindowRecipes = WindowRecipes

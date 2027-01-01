local _, FM = ...

-- Which of your characters makes a craft or learns a recipe (FRV-622): the character dropdown of Picks, Craft and Learn,
-- who of them passes the tab's filters, their order, and the texts that name them (the Character column, the tooltip's
-- "Can be crafted by" / "Can be learned by").
-- A product has one row per character that can make it or learn it (trade/calc/: row.variants, the same list on each
-- of them; nil when only one character has it), each priced from that character's own recipes. A tab shows one of them:
--   * of the characters the dropdown counts (FM.TableChar): the logged-in one by default, one you chose, or all
--   * that pass the tab's filters at their own skill, level, reputation and crafting stations (FM.CrafterOut); where
--     nothing is known of a character it counts as it did before (no limit)
--   * a character that knows the recipe before one that would have to learn it
--   * then by the order of FM.SortCrafters: the logged-in one, the one in the right place, the higher skill, the name
-- The first one's row is the one shown and planned with (its skill-up color, cooldowns, specialization and stock).

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local table_sort = table.sort
local table_concat = table.concat
local string_format = string.format

---------------------------------------------------------------- the character dropdown

FM.CHAR_ALL = "all"

-- The characters the dropdown lists, by name: { key, name, class, current }: every character of this realm and faction
-- whose professions count (FM.CraftCharacters: only the logged-in one while "Count my other characters" is off)
function FM.CharacterChoices()
    local list = {}
    for _, c in ipairs(FM.CraftCharacters and FM.CraftCharacters() or {}) do
        list[#list + 1] = { key = c.key, name = c.name or c.key, class = c.class, current = c.current or nil }
    end
    table_sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- The character chosen (settings.tableChar): FM.CHAR_ALL or a character's key; the logged-in one's while nothing is
-- saved and for a character that is no longer known
function FM.TableChar(settings)
    settings = settings or FM.GetSettings()
    local value, me = settings.tableChar, FM.PlayerName()
    if value == FM.CHAR_ALL then return value end
    if type(value) == "string" and value ~= me then
        for _, c in ipairs(FM.CraftCharacters and FM.CraftCharacters() or {}) do
            if c.key == value then return value end
        end
    end
    return me
end

-- Saves the choice; the logged-in character is the default (nothing saved: whoever is logged in). True when it changed
function FM.SetTableChar(value)
    local settings = FM.GetSettings()
    if FM.TableChar(settings) == value then return false end
    if value == FM.PlayerName() then value = nil end
    settings.tableChar = value
    return true
end

-- Whether an entry of FM.Sources()' profs or unread is of the characters that count (char: FM.TableChar's, nil: all)
local function OfChar(entry, char)
    return char == nil or char == FM.CHAR_ALL or entry.char == char
end

-- The professions any of your characters has, or the one chosen (char), each once, by name: { value (its short name,
-- settings.tableProf), name }
function FM.ProfessionChoices(sources, char)
    local list, seen = {}, {}
    for _, p in ipairs(type(sources) == "table" and sources.profs or {}) do
        local value = p.short or p.value
        if value and not seen[value] and OfChar(p, char) then
            seen[value] = true
            list[#list + 1] = { value = value, name = p.name or value }
        end
    end
    table_sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- The professions ForeverArtisan knows a character has but whose recipes it never read (sources.unread), of the
-- characters that count
function FM.ProfessionsUnread(sources, char)
    local list = {}
    for _, u in ipairs(type(sources) == "table" and sources.unread or {}) do
        if OfChar(u, char) then list[#list + 1] = u end
    end
    return list
end

---------------------------------------------------------------- the profession dropdown (FRV-1292)

-- Its two entries without a profession, in this order above the professions. Each stands for a value of both dropdowns:
-- no profession (settings.tableProf nil), and one character or all of them (settings.tableChar)
FM.PROF_ANY_ONE, FM.PROF_ANY_ALL = "any", "any:all"
FM.PROF_ANY = {
    { value = FM.PROF_ANY_ONE, name = "Any profession (this character)" },
    { value = FM.PROF_ANY_ALL, name = "Any profession (all characters)" },
}

-- The entry shown: the profession chosen, else the "any" entry the character dropdown says. Nothing of it is saved
function FM.ProfessionEntry(settings)
    settings = settings or FM.GetSettings()
    return FM.TableProf(settings) or FM.TableChar(settings) == FM.CHAR_ALL and FM.PROF_ANY_ALL or FM.PROF_ANY_ONE
end

-- An entry chosen; true when it changed. "This character" keeps a character already chosen, from All characters it goes
-- to the logged-in one; a profession leaves the character as it is
function FM.SetProfessionEntry(value)
    local settings = FM.GetSettings()
    if FM.ProfessionEntry(settings) == value then return false end
    if value == FM.PROF_ANY_ALL then
        settings.tableProf = nil
        FM.SetTableChar(FM.CHAR_ALL)
    elseif value == FM.PROF_ANY_ONE then
        settings.tableProf = nil
        if FM.TableChar(settings) == FM.CHAR_ALL then FM.SetTableChar(FM.PlayerName()) end
    else
        settings.tableProf = value
    end
    return true
end

---------------------------------------------------------------- whose rows count

-- The key of a craft's character (the logged-in one's when the craft names none)
local function CharOf(craft)
    return type(craft) == "table" and craft.char or FM.PlayerName()
end

-- A product's rows of the characters that count (char: FM.TableChar's, nil: all)
function FM.CrafterRows(row, char)
    local out = {}
    for _, v in ipairs(type(row.variants) == "table" and row.variants or { row }) do
        if char == nil or char == FM.CHAR_ALL or CharOf(v.craft) == char then out[#out + 1] = v end
    end
    return out
end

-- The reason of Learn's "Exclude BoP" (FRV-1282)
FM.EXCLUDE_BOP = "Exclude BoP"

-- Why a row's character does not pass the filters of Craft ("latest") or Learn ("learn") at its own skill, level,
-- reputation and crafting stations: the filter's name, nil when it passes
function FM.CrafterOut(row, tabId, filters)
    local craft = row.craft
    if type(craft) ~= "table" then return nil end
    if tabId == "latest" then
        -- Include not learned recipes (Craft only: Learn holds nothing else)
        if row.learned == false and not filters.learn then return "Include not learned recipes (off)" end
        -- a crafting station it does not have (FRV-362): only with "Include not learned crafting stations", one over its
        -- skill only within its "Over skill level" cap
        if FM.StationsPass and not FM.StationsPass(craft, filters) then return "Include not learned crafting stations" end
        -- Skill up (FRV-291): at least the color chosen, now or as soon as it can be learned (Gray: every recipe)
        if (filters.skillUp or 0) > 0 and not FM.SkillUpPasses(craft, filters.skillUp) then return "Skill up" end
    end
    if row.learned == false then
        -- one way to learn it within "Over skill level" and "Over character level" (FRV-89, FRV-91), another character's
        -- at its own level (FRV-12); on Craft the level of the ranks it still needs counts too (FRV-1335)
        local maxSkill, maxLevel = FM.RecipeLimits(filters, row.skillNow or craft.skillNow, FM.CraftLevel(craft))
        local ranks = tabId == "latest"
        if not FM.RecipeFits(craft, maxSkill, maxLevel, ranks) then
            if FM.RecipeFits(craft, math.huge, maxLevel, ranks) then return "Over skill level" end
            return FM.RecipeFits(craft, maxSkill, math.huge, ranks) and "Over character level" or "Over skill level, Over character level"
        end
        -- "Over reputation level" (FRV-325): a recipe whose every way asks for a standing it lacks; Craft lists it only
        -- while checked (default off), Learn while its own one is checked (default on)
        local overRep
        if tabId == "learn" then overRep = filters.learnOverRep else overRep = filters.overRep end
        if not overRep and FM.RepLocked and FM.RepLocked(craft) then return "Over reputation level (off)" end
        -- last: a row with this reason passes all of the above (FM.CrafterRow, ui/table/Rows.lua)
        if tabId == "learn" and filters.learnNoBop and FM.BopDrop and FM.BopDrop(craft) then return FM.EXCLUDE_BOP end
    end
    return nil
end

---------------------------------------------------------------- their order

-- The capital cities, each with an Auction House (the client's UiMap table of build 1.60.1: zones of their own)
local CAPITALS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }

-- How well placed a character is, by the map it was last in: 0 best. For a pick whose next step is at the Auction House
-- (a craft it knows, a recipe bought there: route nil or of kind "ah") a capital city, anywhere else 1; for a recipe an
-- NPC teaches or sells the NPC's zone, then its continent (1), then the rest (2, also where one of the two maps is not
-- known). A pattern that only drops has no such place
function FM.CrafterPlace(map, route)
    local kind = type(route) == "table" and route.kind or "ah"
    if kind == "ah" then return CAPITALS[map] and 0 or 1 end
    if kind == "drop" then return 0 end
    local target = FM.OfferMap and FM.OfferMap(route) or nil
    if not (target and map) then return 2 end
    if target == map then return 0 end
    local there, here = FM.MapChain(target), FM.MapChain(map)
    if not (there and here) then return 2 end
    -- one lies inside the other (the last of a chain is its continent)
    for i = 1, #there - 1 do
        if there[i] == map then return 0 end
    end
    for i = 1, #here - 1 do
        if here[i] == target then return 0 end
    end
    return there[#there] == here[#here] and 1 or 2
end

-- A row's character as the column and the tooltip name it: { char, name, class, level, prof, skill, learned, scanned,
-- current }; plain values, kept with a pick
local function Entry(row)
    local craft = row.craft
    local other = craft.other and true or false
    return { char = CharOf(craft), name = craft.charName or craft.char or FM.PlayerName(), class = craft.charClass,
        level = FM.CraftLevel(craft), prof = craft.profName or craft.prof, skill = tonumber(craft.skillNow),
        learned = craft.learned and true or false, scanned = craft.scanned, current = not other }
end

FM.CrafterEntry = Entry

-- A character without a craft (a Stock pick's: who lists the units), as the column names it
function FM.CrafterPlain(char)
    local r = FM.R()
    local info = type(r.charInfo) == "table" and type(r.charInfo[char]) == "table" and r.charInfo[char] or {}
    local class = type(r.chars) == "table" and type(r.chars[char]) == "string" and r.chars[char] or info.class
    return { char = char, name = char, class = class, level = tonumber(info.level), current = char == FM.PlayerName() }
end

-- The rows in the order their characters are named, the first the one that does it: the logged-in character; the better
-- placed one (FM.CrafterPlace); the higher profession skill; the name. routeOf(row): the way a recipe still to learn is
-- learned (default: the cheapest, row.learnRoute). anywhere: where they are does not count. Returns the rows and their
-- characters' entries
function FM.SortCrafters(rows, routeOf, anywhere)
    local info = FM.R().charInfo
    local list = {}
    for _, row in ipairs(rows) do
        local e = Entry(row)
        local map = type(info) == "table" and type(info[e.char]) == "table" and info[e.char].map or nil
        local route
        if not e.learned then
            if routeOf then route = routeOf(row) else route = row.learnRoute or row.route end
        end
        list[#list + 1] = { row = row, entry = e, place = anywhere and 0 or FM.CrafterPlace(map, route) }
    end
    table_sort(list, function(a, b)
        local x, y = a.entry, b.entry
        if x.current ~= y.current then return x.current end
        if a.place ~= b.place then return a.place < b.place end
        if (x.skill or 0) ~= (y.skill or 0) then return (x.skill or 0) > (y.skill or 0) end
        if x.name ~= y.name then return x.name < y.name end
        return tostring(x.char) < tostring(y.char)
    end)
    local sorted, entries = {}, {}
    for i, e in ipairs(list) do sorted[i], entries[i] = e.row, e.entry end
    return sorted, entries
end

-- How far Craft's recipes to learn go by Over skill level (FRV-1335), for its footer: "up to skill 215" with one character
-- (char) and one profession (prof) chosen, else "up to 10 over your skill"; nil while they are not listed, and without a
-- profession also while that filter is off
function FM.CraftSkillNote(filters, char, prof)
    if filters.learn == false then return nil end
    for _, p in ipairs(prof and FM.sources and FM.sources.profs or {}) do
        if p.char == char and (p.value == prof or p.short == prof) and type(p.skill) == "number" then
            return string_format("up to skill %d", math.min(FM.PROFESSION_MAX_SKILL, (FM.RecipeLimits(filters, p.skill))))
        end
    end
    local over = FM.RecipeLimits(filters, 0)
    return over > 0 and string_format("up to %d over your skill", over) or nil
end

-- The products Craft ("latest") or Learn ("learn") lists of a pass, one row each: the Craft rows and the Learn rows of a
-- recipe over the cap of its character's rank (craft.later, FRV-1335); the Learn rows and, with one character chosen, the
-- recipes another character knows and that one could still learn
function FM.CrafterSource(trade, tabId, char)
    if type(trade) ~= "table" then return {} end
    local out = {}
    if tabId ~= "learn" then
        for _, row in ipairs(trade.crafts or {}) do out[#out + 1] = row end
        for _, row in ipairs(trade.learn or {}) do
            if type(row.craft) == "table" and row.craft.later then out[#out + 1] = row end
        end
        return out
    end
    if char == nil or char == FM.CHAR_ALL then return trade.learn or {} end
    for _, row in ipairs(trade.learn or {}) do out[#out + 1] = row end
    for _, row in ipairs(trade.crafts or {}) do
        if row.learned and type(row.variants) == "table" then out[#out + 1] = row end
    end
    return out
end

-- The row of a product that Craft ("latest") or Learn ("learn") shows: of the characters that count (char) with a
-- recipe of the profession chosen (prof, nil: any) those that pass the tab's filters, who knows it before who would
-- learn it (on Craft one over the cap of its rank last), in their order; the characters of two or more are kept on it for that tab (row.crafters[tabId],
-- FM.RowCrafters). Returns the row and, when no character passes, the filter that left its first one out ("Exclude BoP" when
-- that alone leaves one of them out, its row then); nil and why
-- when the tab has no row of it ("Character", "Profession"; no reason for a recipe known already, on Learn)
function FM.CrafterRow(row, tabId, filters, char, prof)
    local mine = FM.CrafterRows(row, char)
    if not mine[1] then return nil, "Character" end
    local rows = {}
    for _, v in ipairs(mine) do
        if FM.CraftInProf(v.craft, prof) then rows[#rows + 1] = v end
    end
    if not rows[1] then return nil, "Profession" end
    local known, new, ahead = {}, {}, {}
    local listed, bop = {}, {}
    for _, v in ipairs(rows) do
        local later = tabId ~= "learn" and type(v.craft) == "table" and v.craft.later
        -- a recipe one of the characters that count knows already is nothing to learn
        if tabId == "learn" and v.learned then return nil end
        listed[#listed + 1] = v
        local out = FM.CrafterOut(v, tabId, filters)
        if not out then
            local list = v.learned and known or later and ahead or new
            list[#list + 1] = v
        elseif out == FM.EXCLUDE_BOP then
            bop[#bop + 1] = v
        end
    end
    local pass = known[1] and known or new[1] and new or ahead
    local why
    if not pass[1] then
        pass = bop[1] and bop or listed
        pass = { pass[2] and FM.SortCrafters(pass)[1] or pass[1] }
        why = FM.CrafterOut(pass[1], tabId, filters)
    end
    local first, entries = pass[1], nil
    if pass[2] then
        local sorted
        sorted, entries = FM.SortCrafters(pass)
        first = sorted[1]
        first.crafters = first.crafters or {}
    end
    if first.crafters then first.crafters[tabId] = entries end
    return first, why
end

-- The characters a row or a pick names: a pick's own, else those FM.CrafterRow kept for the tab, else the one whose
-- craft it is; nil for a row without a craft
function FM.RowCrafters(row, tabId)
    if type(row) ~= "table" then return nil end
    local kept = row.crafters
    if type(kept) == "table" then
        if kept[1] then return kept end
        if tabId and kept[tabId] then return kept[tabId] end
    end
    if type(row.craft) ~= "table" then return nil end
    return { Entry(row) }
end

---------------------------------------------------------------- their names

-- "Bankalt" in the character's class color
local function Label(e)
    return FM.CharacterLabel and FM.CharacterLabel(e) or e.name
end

-- The Character column: "Bankalt", "Bankalt, Miner", "Bankalt and 2 more"; nil without one
function FM.CraftersText(list)
    if type(list) ~= "table" or not list[1] then return nil end
    if #list == 1 then return Label(list[1]) end
    if #list == 2 then return Label(list[1]) .. ", " .. Label(list[2]) end
    return string_format("%s and %d more", Label(list[1]), #list - 1)
end

-- A class by its name in the client's language (Blizzard_FrameXMLBase/Constants.lua), "HUNTER" without it
local function ClassName(class)
    local names = _G.LOCALIZED_CLASS_NAMES_MALE
    local name = type(names) == "table" and names[class] or nil
    return type(name) == "string" and name or class
end

-- What a character is, after its name in the tooltip: "level 60 Hunter", "Cooking 300" (what is not known is left out)
local function About(e)
    local parts = {}
    local class = e.class and ClassName(e.class) or nil
    if e.level and class then
        parts[1] = string_format("level %d %s", e.level, class)
    elseif e.level then
        parts[1] = string_format("level %d", e.level)
    elseif class then
        parts[1] = class
    end
    if e.prof then parts[#parts + 1] = e.skill and string_format("%s %d", e.prof, e.skill) or e.prof end
    return parts
end

-- The tooltip's section (FRV-622): a heading ("Can be crafted by" / "Can be learned by") and one line per character,
-- "Bankalt · level 60 Hunter · Cooking 300"; one character alone on the heading's line, "Can be crafted by Bankalt
-- (level 60 Hunter, Cooking 300)". Returns the lines, the first one the heading; nil without characters
function FM.CraftersLines(list)
    if type(list) ~= "table" or not list[1] then return nil end
    local head = list[1].learned and "Can be crafted by" or "Can be learned by"
    if #list == 1 then
        local about = About(list[1])
        return { head .. " " .. Label(list[1]) .. (about[1] and (" (" .. table_concat(about, ", ") .. ")") or "") }
    end
    local lines = { head }
    for _, e in ipairs(list) do
        local parts = About(e)
        table.insert(parts, 1, Label(e))
        lines[#lines + 1] = table_concat(parts, " · ")
    end
    return lines
end

---------------------------------------------------------------- who of them can make an item (FRV-1334)

-- Whether a recipe's character can learn it now: one known way asks for no more than its skill, its level (not known: no
-- limit, as Learn) and a standing it has (another character's is not known, so it counts as not had: FM.RouteRepLocked). Not
-- one of a specialization it has yet to choose. Estimated skills and patterns that only drop count, as on Learn
local function LearnsNow(craft)
    if craft.learned or craft.later or craft.specNeed then return false end
    local skill, level = tonumber(craft.skillNow) or 0, FM.CraftLevel(craft) or math.huge
    for _, route in ipairs(craft.learn or {}) do
        if (route.req or 0) <= skill and (route.level or 0) <= level
            and not (FM.RouteRepLocked and FM.RouteRepLocked(craft, route)) then return true end
    end
    return false
end

-- A character's full name, "First Surname"; its key while the surname is not known
local function FullName(char)
    local info = FM.R().charInfo
    local full = type(info) == "table" and type(info[char]) == "table" and info[char].full
    return type(full) == "string" and full or char
end

local function FirstName(char)
    return FullName(char):match("^(%S+)") or char
end

-- The characters that can make an item (key: its plain item ID, a variant's too) and those that can learn to now: { can, learn },
-- two lists of entries (FM.CrafterEntry) in the order of FM.SortCrafters without the place; a name is the first name, with the
-- surname where two of your characters share it. nil when nobody can, and while the recipes are not read. Worked out once per
-- item and kept with the sources (sources.who), until they are others (a recipe learned, a skill-up), your level, a standing of
-- yours, what the client knows of the items or "Count my other characters" is. That setting alone builds no new sources: off,
-- only the logged-in character of these counts; on again with sources made without the others, they are made again
function FM.WhoCrafts(key)
    local sources = FM.sources
    if not (sources and type(sources.byChar) == "table" and key) then return nil end
    local others = FM.OtherCharsOn()
    if others and sources.others == false then FM.ForgetSources() end -- (in the background; the next drawing has them)
    local level, reputation, told = FM.PlayerLevel(), FM.reputationVersion, FM.itemsVersion
    local who = sources.who
    if not who or who.level ~= level or who.reputation ~= reputation or who.told ~= told or who.others ~= others then
        who = { level = level, reputation = reputation, told = told, others = others, items = {} }
        sources.who = who
    end
    local found = who.items[key]
    if found ~= nil then return found or nil end
    local can, learn, shared = {}, {}, {}
    local me = sources.me or FM.PlayerName()
    for char, crafts in pairs(others and sources.byChar or { [me] = sources.byChar[me] }) do
        local first = FirstName(char)
        shared[first] = (shared[first] or 0) + 1
        local craft = crafts[key]
        if craft and craft.learned then
            can[#can + 1] = { craft = craft }
        elseif craft and LearnsNow(craft) then
            learn[#learn + 1] = { craft = craft }
        end
    end
    local function Sorted(rows)
        local _, entries = FM.SortCrafters(rows, nil, true)
        for _, e in ipairs(entries) do
            local first = FirstName(e.char)
            e.name = shared[first] > 1 and FullName(e.char) or first
        end
        return entries
    end
    found = (can[1] or learn[1]) and { can = Sorted(can), learn = Sorted(learn) } or false
    who.items[key] = found
    return found or nil
end

-- "Elfiehu (+1) can craft it, Shapri can learn it"; full: every name, "Elfiehu and Retribae can craft it, ..." (made:
-- FM.WhoCrafts'); nil without anybody
function FM.WhoCraftsText(made, full)
    local parts = {}
    local function Part(list, does)
        local n = #list
        if n == 0 then return end
        local names = Label(list[1])
        if full then
            for i = 2, n do names = names .. (i == n and " and " or ", ") .. Label(list[i]) end
        elseif n > 1 then
            names = string_format("%s (+%d)", names, n - 1)
        end
        parts[#parts + 1] = names .. does
    end
    if made then
        Part(made.can, " can craft it")
        Part(made.learn, " can learn it")
    end
    return parts[1] and table_concat(parts, ", ") or nil
end

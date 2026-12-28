local _, FM = ...

-- What a craft needs nearby: the crafting stations of its recipe and the camp features' shared cooldown
-- (trade/Stations.lua plans which station Picks buys and places)
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local string_find = string.find
local string_match = string.match

local patternCache, KnownName = TS.patternCache, TS.KnownName
local UnitsHeld = TS.UnitsHeld
local PatternReq = TS.PatternReq

---------------------------------------------------------------- crafting stations (FRV-362)
-- A crafting station is one of Forever's camp objects a recipe needs nearby (Sewing Machine, Tanning Rack, Iron Oven,
-- ...): an item you place, made by a recipe its Blueprint teaches, that asks for a skill to be placed ("Requires
-- Leatherworking (300)") and is sold on the AH too. ForeverArtisan names it among a recipe's tools and lists it as a
-- recipe of its profession (FM.IsCampRecipe; FM.BuildSources: craft.stations). A tool without such a recipe (an
-- Enchanting rod, the Black Forge) is no station: Picks keeps its plain check for it (trade/picks/Supply.lua Tools). A spell
-- focus that a camp feature of another name serves ("Alchemy Lab": the Alchemy Laboratory, FRV-522), or that
-- ForeverArtisan names no tool for (Cooking's Iron Oven, FRV-545), is found by the recipe's spell in the client's data
-- (trade/RequirementData.lua FM.CRAFT_STATION) and named as that station.

-- Whether a recipe makes a camp object (a crafting station, another camp feature, a campfire kit): its product's item ID
-- says so (trade/RequirementData.lua). Its group in ForeverArtisan is the client's own word for "Camping" (FRV-895)
FM.CAMPFIRE_KITS = { [279981] = true, [279961] = true, [279974] = true } -- Cooking's Basic, Journeyman and Expert one: not
-- among FM.CAMP_ITEMS, since they do not share the camp features' cooldown
function FM.IsCampRecipe(r)
    local id = tonumber(r.itemId)
    return id ~= nil and (FM.CAMPFIRE_KITS[id] or (FM.CAMP_ITEMS or {})[id]) == true
end

-- A recipe's tools (FM.BuildSources; FRV-362, FRV-522, FRV-532): spell, the recipe's; names, the tool names
-- ForeverArtisan read for it, in the client's order (the spell focus first, then the tools you carry: "Alchemy Lab,
-- Philosopher's Stone", "Anvil, Blacksmith Hammer"); camp, the character's stations by name (stationsOf). A tool with a
-- station's name is that station, unless it is a focus the world provides. Each role goes to one tool at most (review
-- round 1 of FRV-522: a flask that needs both):
--   * each tool the client's data names by its items (FM.CRAFT_TOOL: a Blacksmith Hammer, a Philosopher's Stone) is the
--     one whose name is one of those items' names (R.names, else the client's cache);
--   * the spell focus (the client lists it first) is the first one that is not such a tool, and only when the names
--     leave room for it next to the tools. One the world provides (FM.CRAFT_FOCUS, FRV-532): free (a city's Anvil or
--     Forge) it is no tool at all, also when a Camping recipe has its name; place-bound (the Black Anvil) a tool that
--     is no station, with its place. One a camp feature of another name serves (FM.CRAFT_STATION: "Alchemy Lab") is
--     named as that station when the character has its Camping recipe, else left as it is. A name that is that
--     station already (a Sewing Machine) takes no tool's place; when the names leave no room for the station (Cooking's
--     recipes name no tool, the Iron Oven's included, FRV-545), it is added;
--   * a tool whose items' names are not known (you never had one) takes a position left, from the last one back.
-- Returns the tools' names, their stations, { [name] = items } for the tools named by their items (nil for none) and
-- { [name] = place } for a place-bound focus ("" when its place is not named; nil for none)
function FM.CraftRequirements(spell, names, camp)
    local isSpell = type(spell) == "number"
    local tools = isSpell and FM.CRAFT_TOOL and FM.CRAFT_TOOL[spell] or nil
    if type(tools) ~= "table" then tools = {} end
    local alias = isSpell and FM.CRAFT_STATION and FM.CRAFT_STATION[spell] or nil
    local world = isSpell and FM.CRAFT_FOCUS and FM.CRAFT_FOCUS[spell] or nil
    -- the character's station that serves the focus, and whether one of the names is it already (FRV-545)
    local served, named
    if alias then
        for _, s in pairs(camp or {}) do
            if s.key == tostring(alias) then served = s break end
        end
        for _, name in ipairs(served and names or {}) do named = named or camp[name] == served end
    end
    -- the positions of the tools no station has the name of
    local rest = {}
    for i, name in ipairs(names) do
        if not (camp and camp[name]) then rest[#rest + 1] = i end
    end
    -- each tool named by its items: at the first position left with the name of one of them
    local at, placed = {}, {}
    for t, items in ipairs(tools) do
        local known = {}
        for _, id in ipairs(items) do
            local name = KnownName(id)
            if name then known[name] = true end
        end
        for _, i in ipairs(rest) do
            if not at[i] and known[names[i]] then
                at[i], placed[t] = items, true
                break
            end
        end
    end
    -- the spell focus: the first one left (a world's focus among all, a station's name too)
    local focusAt
    if (alias or world ~= nil) and #names - (named and 1 or 0) > #tools then
        for i = 1, #names do
            if not at[i] and (world ~= nil or not (camp and camp[names[i]])) then focusAt = i break end
        end
    end
    -- the tools whose names are not known: the positions left, from the last one back
    local left = {}
    for _, i in ipairs(rest) do
        if not at[i] and i ~= focusAt then left[#left + 1] = i end
    end
    for t = #tools, 1, -1 do
        if not placed[t] and left[1] then
            at[table.remove(left)] = tools[t]
        end
    end
    local list, stations, seen, toolItems, places = {}, {}, {}, nil, nil
    for i, name in ipairs(names) do
        if i == focusAt and world == true then
            -- free in the world (FRV-532): no station, no tool to hold
        elseif i == focusAt and world ~= nil then
            -- only in one place (FRV-532): a tool that is no station, named with its place
            if not seen[name] then
                seen[name] = true
                list[#list + 1] = name
                places = places or {}
                places[name] = type(world) == "string" and world or ""
            end
        else
            local s = camp and camp[name] or (i == focusAt and served) or nil
            local named = s and s.name or name
            -- a station named twice (its own name and the focus it serves) is one
            if not seen[named] then
                seen[named] = true
                list[#list + 1] = named
                if s then stations[#stations + 1] = s end
                if at[i] then
                    toolItems = toolItems or {}
                    toolItems[named] = at[i]
                end
            end
        end
    end
    -- the station no name stands for (FRV-545)
    if served and not named and not focusAt then
        list[#list + 1] = served.name
        stations[#stations + 1] = served
    end
    return list, stations, toolItems, places
end

-- A station's Blueprint (s: a craft's station, FM.BuildSources): the pattern item that teaches the spell of its recipe
-- (s.spell) in the client's data (FRV-458; of two, the lower item ID), else among the items the AddOn knows by name
-- (R.names) the one named "Blueprint: <the station's name>", read again for each new FM.sources
local blueprintKeys, blueprintsFor
-- The pattern item that teaches a recipe's spell in the client's data (FM.PATTERN_SPELL; of two, the lower item ID),
-- nil when no item teaches it (a trainer's recipe, FRV-534)
local function PatternTeacher(spell)
    if not (spell and FM.PATTERN_SPELL) then return nil end
    local teachers = patternCache.teachers
    if not teachers then
        teachers = {}
        for id, taught in pairs(FM.PATTERN_SPELL) do
            if not teachers[taught] or id < teachers[taught] then teachers[taught] = id end
        end
        patternCache.teachers = teachers
    end
    return teachers[spell]
end

local function BlueprintKey(s)
    local teacher = PatternTeacher(s.spell)
    if teacher then return tostring(teacher) end
    local name = s.name
    local built = FM.sources and FM.sources.built or true
    if blueprintsFor ~= built then
        blueprintKeys, blueprintsFor = {}, built
        for key, n in pairs(FM.R().names or {}) do
            local station = type(n) == "string" and string_match(n, "^Blueprint: (.+)$")
            if station then blueprintKeys[station] = key end
        end
    end
    return blueprintKeys[name]
end

-- The skill a station asks for to be placed: its own tooltip line ("Requires Leatherworking (300)", the client's
-- ITEM_MIN_SKILL, read as PatternReq reads a pattern's), else the skill its Blueprint asks for in the client's data
-- (FM.PatternSkill; the Sewing Machine and its Blueprint both ask for Leatherworking 300). ForeverArtisan's recipe of
-- the station names its item and profession, not this skill. nil while neither is known: the item is asked for, a
-- later pass knows it
function FM.StationSkill(s)
    local req = PatternReq(s.key, s.prof)
    if req then return req end
    local blueprint = BlueprintKey(s)
    return blueprint and FM.PatternSkill and FM.PatternSkill(blueprint, s.prof) or nil
end

-- "a Sewing Machine", "an Iron Oven"
function FM.StationName(name)
    name = tostring(name or "?")
    return (string_find(name, "^[AEIOUaeiou]") and "an " or "a ") .. name
end

-- Where you stand with each station a craft needs: { name, key, prof, learned, own, held, placed, req, skill, gap, have }.
-- own: its units in your bags, bank and mail, for another character's craft in that character's as last read (FRV-892; yours
-- too with allStock, "Stock of all characters" of Picks); held: one more when the plan buys one before (bought[name], Picks); placed:
-- until when one you placed stands (trade/Stations.lua, FRV-740; not for another character's craft); req: the skill it
-- asks for to be placed (nil: not known yet, no shortfall then); skill: yours in its profession (the craft's
-- character's); gap: the points you miss. have: you learned its Blueprint (its recipe is among your learned ones), or
-- you hold or placed one and your skill reaches what it asks for. Only own and placed need no purchase (FRV-740): one is
-- used up when it is placed, so with its Blueprint learned alone a plan still gets one
function FM.CraftStations(craft, bought, allStock)
    local out = {}
    local char = type(craft) == "table" and craft.other and craft.char or nil
    for _, s in ipairs(type(craft) == "table" and type(craft.stations) == "table" and craft.stations or {}) do
        local own = UnitsHeld(s.key, char) + (char and allStock and UnitsHeld(s.key) or 0)
        local held = own + (bought and bought[s.name] and 1 or 0)
        local placed = not craft.other and FM.StationPlaced and FM.StationPlaced(s.key) or nil
        local req = FM.StationSkill(s)
        local skill = tonumber(s.skill) or 0
        local gap = req and math.max(0, req - skill) or 0
        out[#out + 1] = { name = s.name, key = s.key, prof = s.prof, learned = s.learned, own = own, held = held,
            placed = placed, req = req, skill = skill, gap = gap,
            have = (s.learned or ((held > 0 or placed ~= nil) and gap == 0)) and true or false }
    end
    return out
end

-- The skill a station misses, after its line: " It needs Leatherworking 300 to be placed, you have 297." ("" for none)
function FM.StationShortText(s)
    if not (type(s) == "table" and s.req and (s.gap or 0) > 0) then return "" end
    return string.format(" It needs %s %d to be placed, you have %d.", s.prof or "?", s.req, s.skill or 0)
end

-- Whether a recipe's crafting stations let it count on Picks and Craft (FRV-362), by the tab's filters: "Include not
-- learned crafting stations" (stations) and under it "Over skill level" (stationOverSkill) with its cap. Every station
-- must pass: one you have does; one you lack only while Include not learned crafting stations is checked, and one that
-- asks for more skill than yours only within Over skill level's cap. Returns true, nil and the first station over your
-- skill that passed (Picks: information only, as "Level for"), or false and why: "needs a Sewing Machine you do not
-- have (Include not learned crafting stations)", "needs a Sewing Machine (Leatherworking 300, you have 297; Over skill
-- level for crafting stations is off)". Picks (FRV-407) passes onAH(s), true while one is on the AH: a station you lack
-- but your skill can place then passes whatever Include not learned crafting stations says (the plan buys it); with
-- none on the AH that filter decides: unchecked "needs a Sewing Machine: none on the AH (Include not learned crafting
-- stations)", checked it passes as information only (the fourth value: the first such station)
function FM.StationsPass(craft, filters, bought, onAH)
    filters = type(filters) == "table" and filters or {}
    local over, none
    for _, s in ipairs(FM.CraftStations(craft, bought, filters.allStock == true and filters.noStock ~= true)) do
        if not s.have then
            local name = FM.StationName(s.name)
            if s.gap > 0 then
                local cap = tonumber(filters.stationOverSkillCap) or 0
                local limit
                if not filters.stations then
                    limit = "Include not learned crafting stations is off"
                elseif not filters.stationOverSkill then
                    limit = "Over skill level for crafting stations is off"
                elseif s.gap > cap then
                    limit = string.format("Over skill level cap for crafting stations is %d", cap)
                end
                if limit then
                    return false, string.format("needs %s (%s %d, you have %d; %s)", name, s.prof or "?", s.req, s.skill, limit)
                end
                over = over or s
            elseif onAH then
                if not onAH(s) then
                    if not filters.stations then
                        return false, string.format("needs %s: none on the AH (Include not learned crafting stations)", name)
                    end
                    none = none or s
                end
            elseif not filters.stations then
                return false, string.format("needs %s you do not have (Include not learned crafting stations)", name)
            end
        end
    end
    return true, nil, over, none
end

-- Whether a crafting station is a camp feature: one of the shared cooldown (FM.CAMP_ITEMS), which its character places
function FM.IsCampStation(s)
    return type(s) == "table" and type(s.name) == "string"
        and (s.key == nil or not FM.CAMP_ITEMS or FM.CAMP_ITEMS[tonumber(s.key)]) and true or false
end

-- A pick's recipe with the camp stations its materials are crafted at beside its own (FRV-1003: the entries of
-- pick.stations with mat), but those it needs no more (FM.StationDone); the recipe itself without any
function FM.CampWith(craft, pick)
    local list
    for _, s in ipairs(type(pick) == "table" and type(pick.stations) == "table" and pick.stations or {}) do
        if s.mat and not (s.done or FM.StationDone and FM.StationDone(pick, s)) then
            if not list then
                list = {}
                for _, own in ipairs(type(craft.stations) == "table" and craft.stations or {}) do list[#list + 1] = own end
            end
            list[#list + 1] = s
        end
    end
    return list and { stations = list, other = craft.other, char = craft.char } or craft
end

-- The camp features a craft needs that its character has to place (FRV-952): its crafting stations of the shared cooldown
-- (FM.IsCampStation) less one you placed that still stands (FRV-740; not seen for another character). Returns that
-- character's key and the stations' names, each once
function FM.CampToPlace(craft)
    local names, seen = {}, {}
    if type(craft) ~= "table" then return FM.PlayerName(), names end
    for _, s in ipairs(type(craft.stations) == "table" and craft.stations or {}) do
        local name = type(s) == "table" and s.name
        if FM.IsCampStation(s) and not seen[name]
            and not (not craft.other and FM.StationPlaced and FM.StationPlaced(s.key)) then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    return craft.other and craft.char or FM.PlayerName(), names
end

-- Your camp features' cooldown as the client answers it for one you hold in your bags or bank (FM.ItemCooldownLeft in
-- trade/Cooldowns.lua, which also knows one that began before the computer's last start, FRV-1006). The first held one that
-- answers speaks for all. Returns the seconds left, nil for none, and whether that "none" is an answer (false: no camp
-- feature held, or an answer that says nothing: secret, missing, a cooldown on hold, the global cooldown)
do -- (a scope of its own: the one file's main chunk was at Lua 5.1's 200 locals until FRV-1070)
local function CampItemLeft()
    if type(FM.CAMP_ITEMS) ~= "table" or not FM.Owned or not FM.ItemCooldownLeft then return nil, false end
    for id in pairs(FM.CAMP_ITEMS) do
        if type(id) == "number" and (FM.Owned(tostring(id)) or 0) > 0 then
            local left = FM.ItemCooldownLeft(id)
            if left ~= nil then return left or nil, true end
        end
    end
    return nil, false
end

-- The camp features' shared cooldown left for a character (nil: yours), in seconds; nil: none, or not known (FRV-523): every
-- camp feature is in the client's spell category 97 with one cooldown of 1 hour (trade/RequirementData.lua FM.CAMP_ITEMS),
-- which starts when one is placed. Yours is the client's answer while one runs; else, and for another character, it is an
-- hour from the last one it placed with this AddOn loaded (FM.StationLast, FRV-952). The client answers "none" also
-- before it knows (right after a login, FRV-640), so that counts only once the shortest cooldown is over: a perk of the
-- Camping Field Guide takes up to a quarter off, and no API names it
function FM.CampCooldownLeft(char)
    local COOLDOWN, SHORTEST = 3600, 2700
    local left, none
    if char == nil or char == FM.PlayerName() then left, none = CampItemLeft() end
    if left then return left end
    local at = FM.StationLast and FM.StationLast(char)
    local since = at and FM.Now() - at
    if not since or since < 0 or since >= (none and SHORTEST or COOLDOWN) then return nil end
    return COOLDOWN - since, true
end
end

-- The notes of a plan's crafting stations about the camp features' shared cooldown (FRV-523): one placed, the next an
-- hour later, so a plan's picks of different stations cannot all have one of your own at once. list: per pick, in the
-- plan's order, the names of its stations ({} for none); left: the seconds the cooldown still runs (nil: none, or not
-- known). The first station is the one you place now; each further, different one is placed an hour after the one
-- before it. Returns per pick its lines (nil: none): the first station's picks only while the cooldown runs, "Your camp
-- features are on cooldown for 37 min: use a placed Tanning Rack, or wait."; a further station's picks "Camp features
-- share a 1 hour cooldown: place a Sewing Machine an hour after a Tanning Rack, or use one someone placed." who: the other
-- character whose picks these are (FRV-952), nil: yours
function FM.CampNotes(list, left, who)
    local order, before = {}, {}
    for _, names in ipairs(list) do
        for _, name in ipairs(names) do
            if before[name] == nil then
                before[name] = order[#order] or false
                order[#order + 1] = name
            end
        end
    end
    local first, out = order[1], {}
    for i, names in ipairs(list) do
        local lines, seen = {}, {}
        for _, name in ipairs(names) do
            if not seen[name] then
                seen[name] = true
                if name ~= first then
                    lines[#lines + 1] = string.format("Camp features share a 1 hour cooldown: place %s an hour after %s, or "
                        .. "use one someone placed.", FM.StationName(name), FM.StationName(before[name]))
                elseif type(left) == "number" and left > 0 then
                    lines[#lines + 1] = string.format("%s camp features are on cooldown for %d min: use a placed %s, or wait.",
                        who and who .. "'s" or "Your", math.ceil(left / 60), name)
                end
            end
        end
        out[i] = lines[1] and lines or nil
    end
    return out
end

-- The camp notes on a plan's picks (FM.ComputePicks, after each pick has its row back): the stations of the picks in the
-- plan that craft (Craft and sell, Craft and wait, a recipe to learn; not a Stock pick, a flip, a resell, a pick out of
-- scope or a completed one, FRV-1006), and of the materials they craft (FRV-1003, FM.CampWith), in the plan's order, each
-- character's on their own: the cooldown is the one's who places it (FRV-952). leftOf(char): the seconds its cooldown still
-- runs (FM.CampCooldownLeft; nil: not told). The lines are orange notes marked camp; a pick's earlier ones go first (a frozen pick keeps its lines, FRV-404). Since
-- FRV-1215 the picks of a plan need one station a character, so two different ones are one pick's: its recipe's and a material's
function FM.AddCampNotes(picks, leftOf)
    local lists, order = {}, {}
    for i, p in ipairs(picks) do
        local reasons = type(p.reasons) == "table" and p.reasons or {}
        for k = #reasons, 1, -1 do
            if type(reasons[k]) == "table" and reasons[k].camp then table.remove(reasons, k) end
        end
        local craft = type(p.row) == "table" and p.row.craft
        if not p.extra and not p.waits and not p.done and (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and type(craft) == "table" then
            local who, names = FM.CampToPlace(FM.CampWith(craft, p))
            if names[1] then
                if not lists[who] then
                    lists[who] = {}
                    order[#order + 1] = who
                end
                lists[who][i] = names
            end
        end
    end
    for _, who in ipairs(order) do
        local list = {}
        for i = 1, #picks do list[i] = lists[who][i] or {} end
        for i, lines in pairs(FM.CampNotes(list, leftOf and leftOf(who), who ~= FM.PlayerName() and who or nil)) do
            local p = picks[i]
            p.reasons = type(p.reasons) == "table" and p.reasons or {}
            for _, text in ipairs(lines) do p.reasons[#p.reasons + 1] = { "n", text, "|cFFFF9933", camp = true } end
        end
    end
end

-- Handed on to the files after this one
TS.PatternTeacher = PatternTeacher

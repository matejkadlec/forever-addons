local _, ns = ...

-- The pure logic of the recipient list on Send Mail (FRV-658), no game calls (tested in
-- tests/foreverenhancedmailbox/recipients_test.lua): comparing names, the latest recipients, which characters the list
-- holds and in which order, an entry's text, and the limit on the players whose level and class are remembered.
-- Recipients.lua reads the game and draws the list.
--   An alt: { name (first name and surname), level, class (token, "HUNTER") }, a recent recipient: { name, time }

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local math_max = math.max
local string_format = string.format
local string_lower = string.lower
local string_upper = string.upper
local table_insert = table.insert
local table_remove = table.remove
local table_sort = table.sort
local table_concat = table.concat

-- Number of last recipients shown: 1 to 20, and as many are kept, so a higher number shows more at once
ns.RECIPIENTS_MIN, ns.RECIPIENTS_MAX = 1, 20
-- Players whose level and class are remembered at most (the newest stay)
ns.KNOWN_MAX = 500

-- A typed name without the spaces around it and double ones inside; nil for an empty one
function ns.CleanName(name)
    if type(name) ~= "string" then
        return nil
    end
    name = name:gsub("%s+", " "):match("^ ?(.-) ?$")
    return name ~= "" and name or nil
end

-- "Name-Realm" without its realm
function ns.WithoutRealm(name)
    return name:match("^([^%-]+)%-") or name
end

-- The key two spellings of one character share ("elfiehu ntress", "Elfiehu Ntress-Realm"); nil without a name
function ns.NameKey(name)
    name = ns.CleanName(name)
    return name and string_lower(ns.CleanName(ns.WithoutRealm(name)) or name) or nil
end

-- The first name of "Firstname Surname"
function ns.FirstName(name)
    return name:match("^(%S+)") or name
end

-- A typed name as the game writes names: a capital at the start of each word, the rest small ("ölümsüz CEVAT" ->
-- "Ölümsüz Cevat"). The first letter is taken whole, one beyond ASCII is two bytes; a realm stays as typed
function ns.Capitalized(name)
    local who, realm = name:match("^([^%-]*)(.*)$")
    who = string_lower(who):gsub("%S+", function(word)
        return (word:gsub("^[%z\1-\127\194-\244][\128-\191]*", string_upper))
    end)
    return who .. realm
end

-- The alt a typed name means: its whole name, or a first name only one of the alts has; nil for someone else
function ns.FindAlt(alts, name)
    local key = ns.NameKey(name)
    if not key then
        return nil
    end
    local found
    for _, alt in ipairs(alts) do
        if ns.NameKey(alt.name) == key then
            return alt
        end
        if string_lower(ns.FirstName(alt.name)) == key then
            if found then
                found = false
            elseif found == nil then
                found = alt
            end
        end
    end
    return found or nil
end

-- Whether a mail's sender may be one of your characters. own: { [name key] = true }, whole names, and first names alone where
-- the game told no more. A sender by the first name alone is any character of that first name
function ns.IsOwnName(own, sender)
    local key = ns.NameKey(sender)
    if not key or own[key] or own[ns.FirstName(key)] then
        return true
    end
    for name in pairs(own) do
        if ns.FirstName(name) == key then
            return true
        end
    end
    return false
end

-- Add the characters the game lists as yours ({ { name, sameRealm }, ... }) to the recorded alts, each one once.
-- Those the game names with another realm ("Name-Realm", not sameRealm) stay out, and the names in skip
-- ({ [name key] = true })
function ns.AddListed(alts, listed, skip)
    for _, entry in ipairs(listed) do
        local here = entry.sameRealm or not entry.name:find("-", 1, true)
        local name = here and ns.CleanName(ns.WithoutRealm(entry.name))
        if name and not skip[ns.NameKey(name)] and not ns.FindAlt(alts, name) then
            alts[#alts + 1] = { name = name }
        end
    end
end

-- Put a recipient at the front of the latest ones (newest first), its older entry dropped. The 20 latest who are no
-- alts are kept, and every alt beside them (there are only so many of those), so the list can always show the number
-- set, with the alts and without them
function ns.AddRecent(recents, name, time, alts)
    local key = ns.NameKey(name)
    if not key then
        return
    end
    for i = #recents, 1, -1 do
        if ns.NameKey(recents[i].name) == key then
            table_remove(recents, i)
        end
    end
    table_insert(recents, 1, { name = name, time = time })
    local others = 0
    for i = 1, #recents do
        if recents[i] and not ns.FindAlt(alts, recents[i].name) then
            others = others + 1
        end
    end
    for i = #recents, 1, -1 do
        if others <= ns.RECIPIENTS_MAX then
            break
        end
        if not ns.FindAlt(alts, recents[i].name) then
            table_remove(recents, i)
            others = others - 1
        end
    end
end

-- The list: the latest options.count recipients who are no alts, and the alts beside them, which never count: every
-- one with options.alts on, however many there are; off, only those mailed as lately as these recipients. Never
-- options.own, the character you are on. Who was mailed most recently comes first; the same time, or never mailed: by
-- name
--   { { name, level, class, alt = true for an alt, time (0: never mailed) }, ... }
function ns.RecipientList(alts, recents, options)
    local ownKey = ns.NameKey(options.own)
    local list, entryOf = {}, {}
    local function Add(name, alt, time)
        local entry = { name = name, level = alt and alt.level, class = alt and alt.class, alt = alt and true or nil,
            time = time }
        list[#list + 1] = entry
        entryOf[ns.NameKey(name)] = entry
    end
    if options.alts then
        for _, alt in ipairs(alts) do
            if ns.NameKey(alt.name) ~= ownKey then
                Add(alt.name, alt, 0)
            end
        end
    end
    -- newest first, whatever order the saved ones are in
    local latest = {}
    for i, recent in ipairs(recents) do
        latest[i] = recent
    end
    table_sort(latest, function(a, b)
        if a.time ~= b.time then
            return a.time > b.time
        end
        return string_lower(a.name) < string_lower(b.name)
    end)
    local shown = 0
    for _, recent in ipairs(latest) do
        local alt = ns.FindAlt(alts, recent.name)
        local name = alt and alt.name or recent.name
        local key = ns.NameKey(name)
        local entry = entryOf[key]
        if entry then
            if recent.time > entry.time then
                entry.time = recent.time
            end
        elseif key ~= ownKey and shown < options.count then
            Add(name, alt, recent.time)
            shown = shown + (alt and 0 or 1)
        end
    end
    table_sort(list, function(a, b)
        if a.time ~= b.time then
            return a.time > b.time
        end
        local left, right = string_lower(a.name), string_lower(b.name)
        if left ~= right then
            return left < right
        end
        return a.name < b.name
    end)
    return list
end

-- How each entry of the list is called: by its first name, or by its whole name when two entries share the first one
function ns.RecipientNames(list)
    local count = {}
    for _, entry in ipairs(list) do
        local first = string_lower(ns.FirstName(entry.name))
        count[first] = (count[first] or 0) + 1
    end
    local names = {}
    for i, entry in ipairs(list) do
        local first = ns.FirstName(entry.name)
        names[i] = count[string_lower(first)] > 1 and entry.name or first
    end
    return names
end

-- An entry's text: "Elfiehu (level 60 Hunter)" with the name in its class color (colorCode: "|cffaad372") and the rest
-- in white; "Somename (unknown)" all in white when neither is known, only the one that is known else
function ns.RecipientText(name, level, className, colorCode)
    local what
    if level and className then
        what = string_format(L.RECIPIENT_BOTH, level, className)
    elseif level then
        what = string_format(L.RECIPIENT_LEVEL, level)
    else
        what = className or L.RECIPIENT_UNKNOWN
    end
    return table_concat({ colorCode or "|cffffffff", name, "|r|cffffffff (", what, ")|r" })
end

-- Keep the newest players of { [key] = { level, class, seen } } when they are more than the limit; those in keep
-- ({ [key] = true }, the recipients) stay whatever their age
function ns.PruneKnown(known, limit, keep)
    local keys, kept = {}, 0
    for key in pairs(known) do
        if keep and keep[key] then
            kept = kept + 1
        else
            keys[#keys + 1] = key
        end
    end
    if #keys + kept <= limit then
        return
    end
    table_sort(keys, function(a, b)
        if known[a].seen ~= known[b].seen then
            return known[a].seen > known[b].seen
        end
        return a < b
    end)
    for i = math_max(0, limit - kept) + 1, #keys do
        known[keys[i]] = nil
    end
end

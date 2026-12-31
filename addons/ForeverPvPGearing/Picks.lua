local _, ns = ...

-- The picks Honor does not buy (FRV-683), pure logic without game calls (tested in
-- tests/foreverpvpgearing/picks_test.lua): which of Data/Picks.lua are a character's, what is left for one by what
-- Character.lua read (Reals, quests, standings), the lines that say it, what one is compared with and why it is not
-- listed, and what the window shows of them all. How a pick enters the plan: Plan.lua.

local ipairs = ipairs
local pairs = pairs
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort

-- From this standing on a vendor is cheaper (ns.HONORED_FACTOR)
local HONORED = 6
-- [standing] = the reputation it starts at, all of it counted (Neutral starts at 0)
ns.STANDING_STARTS = { [5] = 3000, [6] = 9000, [7] = 21000, [8] = 42000 }

-- [item] = true: what the quests ask for, counted in the bags
ns.QUEST_ITEMS = {}
for _, quest in pairs(ns.QUESTS) do
    if quest.item then
        ns.QUEST_ITEMS[quest.item] = true
    end
end

function ns.IsPickFor(id, class, faction)
    local pick = ns.PICKS[id]
    return pick ~= nil and pick.classes[class] == true and (not pick.faction or pick.faction == faction)
end

-- The slot a reward or a pick goes in
function ns.SlotOf(id)
    return (ns.ITEMS[id] or ns.PICKS[id]).slot
end

-- The same for the player to read: a relic is worn in the ranged slot
function ns.SlotText(id)
    local pick = ns.PICKS[id]
    return ns.L.SLOTS[pick and pick.relic and "relic" or ns.SlotOf(id)]
end

-- What a pick is worth besides its stats, for a built-in profile
function ns.PickFlat(id, profile)
    local flat = ns.PICKS[id].flat or 0
    if type(flat) == "table" then
        return flat[profile] or 0
    end
    return flat
end

-- The standing a reputation is in, 4 (Neutral) and less as 4
local function StandingOf(reputation)
    local standing = 4
    for at, start in pairs(ns.STANDING_STARTS) do
        standing = reputation >= start and math_max(standing, at) or standing
    end
    return standing
end

-- What a vendor's price in gold is at Neutral, for a player with this reputation
function ns.NeutralGold(gold, reputation)
    return StandingOf(reputation) >= HONORED and math_floor(gold / ns.HONORED_FACTOR + 0.5) or gold
end

-- What a pick takes and what of it is there, held = ns.HeldItems, seen = what the vendors showed (Vendor.lua): { [item]
-- = { gold = at Neutral, standing } }, which wins over the list. Returns { source, have, need, left, ready = nothing is left,
-- and for a quest: quest = its entry, done = turned in, on = in the quest log (nil: not read yet); for a standing: key
-- = the one in ns.REPUTATIONS, name, standing, gold = the price once it is reached }. What was not read yet counts as
-- nothing
function ns.PickProgress(id, faction, char, held, seen)
    local pick = ns.PICKS[id]
    local progress = { source = pick.source, have = 0, need = 0 }
    if pick.source == "real" then
        progress.have, progress.need = char.real and char.real.amount or 0, pick.reals
    elseif pick.source == "quest" then
        local quest = pick.quest[faction]
        local state = (char.quests or {})[quest]
        progress.quest, progress.done = ns.QUESTS[quest], state == "done"
        if state then
            progress.on = state == "on"
        end
        if progress.quest.item then
            progress.have, progress.need = held[progress.quest.item] or 0, progress.quest.count
        end
    else
        local reputation = ns.REPUTATIONS[pick.reputation][faction]
        local offer = seen and seen[id] or {}
        progress.key, progress.name = pick.reputation, reputation.name
        progress.standing, progress.gold = offer.standing or pick.standing, offer.gold or pick.gold
        progress.have = math_max(0, (char.standings or {})[reputation.id] or 0)
        progress.need = ns.STANDING_STARTS[progress.standing]
        if StandingOf(math_max(progress.have, progress.need)) >= HONORED then
            progress.gold = math_floor(progress.gold * ns.HONORED_FACTOR + 0.5)
        end
    end
    progress.left = math_max(0, progress.need - progress.have)
    progress.ready = progress.done or (progress.left == 0 and progress.need > 0)
    return progress
end

-- A price in gold to the silver: the list's was not always seen at the vendor
local function AboutGold(copper)
    return ns.PriceText({ gold = math_floor(copper / 100) * 100 })
end

-- What is left for a pick of the plan (an entry of ns.MakePlan's picks), short: "43 Reals to go", "14 Ogre Warbeads to
-- go", "2,150 reputation to go". name gives an item's name; todo colors what is missing (ns.ToDo in the chat, else nil)
function ns.PickLeft(entry, name, todo)
    local L, progress = ns.L, entry.progress
    todo = todo or ns.Plain
    if progress.source == "real" then
        if entry.after then
            return string_format(L.PICK_REALS_AFTER, todo(string_format(L.PICK_REALS, progress.need)), name(entry.after))
        end
        return progress.ready and L.PICK_REALS_READY
            or string_format(L.SHORT_TO_GO, todo(string_format(L.PICK_REALS, progress.left)))
    elseif progress.source == "quest" then
        if progress.done then
            return L.PICK_QUEST_DONE
        elseif progress.need == 0 then
            return string_format(L.PICK_QUEST_SHORT, progress.quest.name)
        elseif progress.ready then
            return string_format(L.PICK_QUEST_READY, progress.quest.name)
        end
        return string_format(L.SHORT_TO_GO, todo(string_format(L.PICK_ITEMS, progress.left, progress.quest.itemName)))
    elseif progress.ready then
        return string_format(L.PICK_BUY, AboutGold(progress.gold))
    end
    return string_format(L.SHORT_TO_GO, todo(string_format(L.PICK_REPUTATION, ns.Thousands(progress.left))))
end

-- What to do for a pick of the plan, one line (name and todo as for ns.PickLeft):
--   "Howler's Furs: 43 Tarnished Undermine Real to go: 1 per boss in level 55+ dungeons, ...; Pix Xizzix, Booty Bay"
--   "Beads of Ogre Might: quest Falrin's Vendetta in Dire Maul: 25 Ogre Warbeads, you have 11"
--   "Stormpike Soldier's Pendant: Honored with the Stormpike Guard, 2,150 reputation to go"
function ns.PickLine(entry, name, todo)
    local L, progress, text = ns.L, entry.progress, nil
    todo = todo or ns.Plain
    if progress.source == "real" then
        local vendor = ns.VendorOf("real")
        if entry.after then
            text = string_format(L.PICK_REAL_AFTER, todo(string_format(L.PICK_REAL_AMOUNT, progress.need)),
                name(entry.after))
        elseif progress.ready then
            text = string_format(L.PICK_REAL_READY, progress.need, progress.have, vendor.name)
        else
            text = string_format(L.PICK_REAL, todo(string_format(L.PICK_REAL_AMOUNT, progress.left)), vendor.name)
        end
    elseif progress.source == "quest" then
        local quest = progress.quest
        text = string_format(L.PICK_QUEST, quest.name, quest.place)
        if progress.done then
            text = string_format(L.PICK_QUEST_IS_DONE, text)
        else
            if quest.item then
                local items = string_format(L.PICK_ITEMS, quest.count, quest.itemName)
                text = string_format(L.PICK_QUEST_ITEMS, text, progress.ready and items or todo(items), progress.have)
            end
            if progress.on == false then
                text = text .. L.PICK_QUEST_NOT_TAKEN
            end
        end
    else
        text = string_format(L.PICK_STANDING, L.STANDINGS[progress.standing], progress.name)
        if progress.ready then
            text = string_format(L.PICK_STANDING_REACHED, text, AboutGold(progress.gold))
        else
            text = string_format(L.PICK_STANDING_LEFT, text,
                todo(string_format(L.PICK_REPUTATION, ns.Thousands(progress.left))))
        end
    end
    return string_format(L.LINE_PAY, name(entry.id), text)
end

-- Why a reward left the plan: "Howler's Furs is better: 43 Reals to go"
function ns.BetterText(entry, name, todo)
    return string_format(ns.L.PICK_BETTER, name(entry.id), ns.PickLeft(entry, name, todo))
end

-- The purchase for Reals that comes first (the cap on them does not let two be saved for), nil for none
function ns.RealPick(picks)
    for _, entry in ipairs(picks or {}) do
        if entry.progress.source == "real" and entry.state == "get" and not entry.after then
            return entry
        end
    end
    return nil
end

-- The picks of a class and faction, by their ID
function ns.PicksOf(class, faction)
    local list = {}
    for id in pairs(ns.PICKS) do
        if ns.IsPickFor(id, class, faction) then
            list[#list + 1] = id
        end
    end
    table_sort(list)
    return list
end

--------------------------------------------------------------------------------
-- What a pick is compared with, and why one is not listed (FRV-1256)
--------------------------------------------------------------------------------

-- Less than this is no difference
local LEAST_GAIN = 0.05

-- What the character has for a slot, the best first, as many as are worn there at once (places): { { item, value }, ... }.
-- entries: the plan's picks, for those owned; trinket = the PvP trinket when its place is taken
function ns.PickRivals(state, entries, slot, places, trinket)
    local list, seen = {}, {}
    local function Add(item, value)
        if value and item ~= trinket and not seen[item] then
            seen[item], list[#list + 1] = true, { item = item, value = value }
        end
    end
    for _, worn in ipairs(state.worn or {}) do
        if worn.slot == slot then
            Add(worn.item, worn.value)
        end
    end
    for _, entry in ipairs(entries) do
        if entry.state == "owned" and entry.slot == slot then
            Add(entry.id, entry.value)
        end
    end
    for id in pairs(state.owned) do
        if ns.ITEMS[id] and ns.ITEMS[id].slot == slot then
            Add(id, state.values[id])
        end
    end
    table_sort(list, function(a, b)
        return a.value > b.value or (a.value == b.value and a.item < b.item)
    end)
    while #list > places do
        list[#list] = nil
    end
    return list
end

-- Why a pick to get is not listed: { kind = a key of ns.L.PICK_WHY, item = the one that is better, by = by how much }.
-- better: the pick listed in its place (only = they exclude each other)
function ns.PickWhy(entry, better, only)
    if entry.effect then
        return { kind = entry.unfit and entry.slot or "effect" }
    elseif only or entry.only then
        return { kind = "only", item = only or entry.only }
    elseif entry.gain >= LEAST_GAIN then
        return { kind = "slot", item = better, by = entry.gain }
    elseif entry.breaks then
        return { kind = "set" }
    end
    local rival = entry.rivals and entry.rivals[#entry.rivals]
    if not rival then
        return { kind = "hands" }
    end
    local by = rival.value - entry.value
    return { kind = by >= LEAST_GAIN and "less" or "same", item = rival.item, by = by }
end

-- The same as text: "4.1 less than your Signet Ring"
function ns.PickWhyText(entry, name)
    local L, why = ns.L, entry.why
    if why.kind == "effect" then
        return L.PICK_EFFECTS[entry.effect]
    elseif why.kind == "less" or why.kind == "slot" then
        return string_format(L.PICK_WHY[why.kind], string_format("%.1f", why.by), name(why.item))
    end
    return string_format(L.PICK_WHY[why.kind], why.item and name(why.item))
end

-- "+11.0 against your Blackstone Ring, +2.6 against your Cutthroat's Signet", nil unless two are worn in its slot
function ns.AgainstText(entry, name)
    local rivals = entry.rivals or {}
    if #rivals < 2 then
        return nil
    end
    local function Against(rival)
        return string_format(ns.L.PICK_AGAINST, string_format("%+.1f", entry.value - rival.value), name(rival.item))
    end
    return Against(rivals[2]) .. ", " .. Against(rivals[1])
end

--------------------------------------------------------------------------------
-- What the window shows of them (FRV-1256)
--------------------------------------------------------------------------------

-- The sources in the window's order
local SOURCES = { "reputation", "real", "quest" }

-- The picks to get by their source: { { source, entries }, ... }, each the best gain first and what no weights tell last
function ns.PickGroups(plan)
    local groups, by = {}, {}
    local function Add(entry)
        local source = entry.progress.source
        by[source] = by[source] or {}
        by[source][#by[source] + 1] = entry
    end
    for _, entry in ipairs(plan.picks) do
        if entry.state == "get" then
            Add(entry)
        end
    end
    for _, list in pairs(by) do
        table_sort(list, function(a, b)
            return a.gain > b.gain or (a.gain == b.gain and a.id < b.id)
        end)
    end
    for _, entry in ipairs(plan.others) do
        if entry.why.kind == "effect" then
            Add(entry)
        end
    end
    for _, source in ipairs(SOURCES) do
        if by[source] then
            groups[#groups + 1] = { source = source, entries = by[source] }
        end
    end
    return groups
end

-- The picks to get that are in none of those groups, each with its why
function ns.OtherPicks(plan)
    local list = {}
    for _, entry in ipairs(plan.others) do
        if entry.why.kind ~= "effect" then
            list[#list + 1] = entry
        end
    end
    return list
end

-- The tip of the line below the aim names this many
local TIP_PICKS = 8

-- The line below the aim, "Also worth getting: Don Julio's Band and 3 more", and its tooltip's lines; nil when no pick is
-- better than what is worn
function ns.PicksTop(plan, name)
    local L, list = ns.L, {}
    for _, entry in ipairs(plan.picks) do
        if entry.state == "get" then
            list[#list + 1] = entry
        end
    end
    if #list == 0 then
        return nil
    end
    table_sort(list, function(a, b)
        return a.gain > b.gain or (a.gain == b.gain and a.id < b.id)
    end)
    local tip = { L.PICKS_TOP_TIP }
    for i = 1, math_min(#list, TIP_PICKS) do
        tip[#tip + 1] = string_format(L.PICKS_TOP_ROW, string_format("%.1f", list[i].gain), name(list[i].id),
            ns.PickLeft(list[i], name))
    end
    tip[#tip + 1] = L.PICKS_TOP_CLICK
    return string_format(#list > 1 and L.PICKS_TOP_MORE or L.PICKS_TOP, name(list[1].id), #list - 1), tip
end

-- Who sells a pick and the NPC's ID, nil for a quest's and where the vendor is not known
function ns.PickVendor(entry, faction)
    local progress = entry.progress
    if progress.source == "real" then
        return ns.VendorOf("real", faction)
    elseif progress.source == "reputation" then
        return ns.VendorOf(progress.key, faction)
    end
    return nil
end

-- The two lines below the name of a pick for a standing, each in its forms from the longest to the shortest:
-- "Finger, Exalted with the Stormpike Guard: 31,560 reputation to go"
-- "Thanthaldis Snowgleam, Alterac Mountains, about 68g"
function ns.StandingLines(entry, faction)
    local L, progress = ns.L, entry.progress
    local slot, standing = ns.SlotText(entry.id), L.STANDINGS[progress.standing]
    local left = ns.Thousands(progress.left)
    local long = progress.ready and L.PICK_ROW_REACHED or string_format(L.SHORT_TO_GO, string_format(L.PICK_REPUTATION, left))
    local short = progress.ready and L.PICK_ROW_REACHED or string_format(L.SHORT_TO_GO, left)
    local notes = { string_format(L.PICK_ROW, slot, standing, progress.name, long),
        string_format(L.PICK_ROW, slot, standing, progress.name, short), string_format(L.PICK_ROW_SHORT, slot, standing, long) }
    -- from 10 gold on without the silver
    local gold = progress.gold >= 100000 and ns.PriceText({ gold = math_floor(progress.gold / 10000) * 10000 })
        or AboutGold(progress.gold)
    local vendor = ns.PickVendor(entry, faction)
    if not vendor then
        return notes, { string_format(L.PICK_ROW_GOLD, gold) }
    end
    return notes, { string_format(L.PICK_ROW_PLACE, vendor.name, L.PLACES[vendor.place or vendor.map] or "?", gold),
        string_format(L.PICK_ROW_VENDOR, vendor.name, gold) }
end

-- Whether one of the battlegrounds' quests of a faction gives reputation with ns.REPUTATIONS[key]
local function QuestsGive(key, faction)
    for _, row in ipairs(ns.BATTLE_QUESTS[faction]) do
        for _, given in ipairs(row.reward.reputation or {}) do
            if given[1] == key then
                return true
            end
        end
    end
    return false
end

-- How a standing is reached, for a pick that still waits for one with a battleground's faction: "About 60 Alterac Valley
-- games, at the 520 reputation a game gives you", then what else gives some of it. Empty for any other pick
function ns.StandingWays(entry, faction, games)
    local L, progress, lines = ns.L, entry.progress, {}
    if progress.source ~= "reputation" or progress.ready then
        return lines
    end
    for battleground, key in pairs(ns.BATTLEGROUND_REPUTATION) do
        if key == progress.key then
            local name = L.BATTLEGROUNDS[battleground]
            local each = ns.ReputationAGame(games, battleground)
            if each then
                local count = math_ceil(progress.left / each)
                lines[1] = string_format(count == 1 and L.PICK_GAMES_ONE or L.PICK_GAMES, count, name,
                    ns.Thousands(math_floor(each + 0.5)))
            else
                lines[1] = string_format(L.PICK_GAMES_UNKNOWN, name, ns.RATE_KNOWN)
            end
            local marks = ns.MARK_QUESTS[ns.BATTLEGROUND_MARK[battleground]]
            lines[2] = string_format(QuestsGive(key, faction) and L.PICK_MARKS_QUESTS or L.PICK_MARKS, ns.TURN_IN_MARKS,
                name, marks.againReputation[1])
        end
    end
    return lines
end

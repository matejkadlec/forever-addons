local _, ns = ...

-- The picks Honor does not buy (FRV-683), pure logic without game calls (tested in
-- tests/foreverpvpgearing/picks_test.lua): which of Data/Picks.lua are a character's, what is left for one by what
-- Character.lua read (Reals, quests, standings), and the lines that say it. How a pick enters the plan: Plan.lua.

local ipairs = ipairs
local pairs = pairs
local type = type
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_sort = table.sort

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

-- What a pick takes and what of it is there, held = ns.HeldItems: { source, have, need, left, ready = nothing is left,
-- and for a quest: quest = its entry, done = turned in, on = in the quest log (nil: not read yet); for a standing: name,
-- standing, gold }. What was not read yet counts as nothing
function ns.PickProgress(id, faction, char, held)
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
        progress.name, progress.standing, progress.gold = reputation.name, pick.standing, pick.gold
        progress.have = math_max(0, (char.standings or {})[reputation.id] or 0)
        progress.need = ns.STANDING_STARTS[pick.standing]
    end
    progress.left = math_max(0, progress.need - progress.have)
    progress.ready = progress.done or (progress.left == 0 and progress.need > 0)
    return progress
end

-- A price in gold to the silver: the vendor's own differs with the standing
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

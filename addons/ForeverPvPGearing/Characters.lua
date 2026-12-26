local _, ns = ...

-- All your characters (FRV-692), pure logic without game calls (tested in tests/foreverpvpgearing/characters_test.lua):
-- the rows of the window's Characters tab from what is saved of each character, their texts and warnings, what the plan
-- of a character that is not logged in needs besides its saved state (the weights, the running week's cap, two weapons),
-- and forgetting one. Planner.lua makes the plans (ns.PlanOf), CharactersTab.lua shows the rows.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_sort = table.sort

local HOUR = 3600
local DAY = 24 * HOUR
local WEEK = 7 * DAY

-- The parts of a character's table that the rows and the plan read as a table
local PARTS = { "honor", "real", "rank", "weeks", "worn", "bags", "bank", "quests", "standings", "turnIns", "games", "skip",
    "weights" }
-- Who can hold two weapons, for a character whose own answer (dual) is not saved yet
local DUAL_WIELD = { WARRIOR = true, HUNTER = true, ROGUE = true }

--------------------------------------------------------------------------------
-- A character that is not logged in
--------------------------------------------------------------------------------

-- Whether what is saved of a character is not enough for its row and plan, or has another format than this build's: only
-- a login on it brings that up to date. A build that changes the format of a part tells the older one here
function ns.NeedsLogin(char)
    for _, part in ipairs(PARTS) do
        if char[part] ~= nil and type(char[part]) ~= "table" then
            return true
        end
    end
    local rank = char.rank
    if rank and (type(rank.level) ~= "number" or type(rank.points) ~= "number" or type(rank.total) ~= "number") then
        return true
    end
    return not (ns.CLASS_BITS[char.class or ""] and (char.faction == "Alliance" or char.faction == "Horde")
        and type(char.time) == "number" and char.honor and type(char.honor.amount) == "number")
end

-- What values its items: the built-in profile it chose, else its class's. A Pawn scale it uses is not known here: Pawn
-- tells the scales of the character that is played. mayUsePawn = true: it may use one, since Pawn is loaded (pawn) or it
-- chose a scale
function ns.SavedWeights(char, pawn)
    local chosen = char.weights and char.weights.profile
    if ns.WEIGHTS[chosen or ""] then
        return { profile = chosen, text = L.PROFILES[chosen] }
    end
    local profile = ns.CLASS_WEIGHTS[char.class]
    return { profile = profile, text = L.PROFILES[profile],
        mayUsePawn = pawn or (char.weights and char.weights.scale) ~= nil }
end

-- Its rank with the running PvP week's cap. One read before the last weekly reset has an older cap; the season's week is
-- the same for every character, so the cap of the one that is played (current: its rank) counts then. weekEnd: the end
-- of the running week, nil while the client does not tell it
function ns.RankNow(rank, time, current, weekEnd)
    if not (rank and weekEnd and time < weekEnd - WEEK and current and current.weekLevel) then
        return rank
    end
    return { level = rank.level, points = rank.points, needed = rank.needed, total = rank.total,
        weekLevel = current.weekLevel, weekCap = current.weekCap }
end

-- Whether it can hold a weapon in each hand
function ns.HoldsTwoWeapons(char)
    if char.dual == nil then
        return DUAL_WIELD[char.class] == true
    end
    return char.dual == true
end

--------------------------------------------------------------------------------
-- The rows
--------------------------------------------------------------------------------

-- A row for each saved character, the one that is played (own) first, then by when each was seen last: { key, name,
-- server = its server's number, char, own, time, stale = it has to log in first, status = ns.StatusOf, plan and info =
-- its plan (nil without one) }. Another character that was never read has no row: the AddOn was off at each of its logins,
-- so the next one need not change that (FRV-1090). SettingsOf(name, own) gives the settings a character uses, PlanOf(key)
-- its plan and info
function ns.CharacterRows(characters, own, SettingsOf, PlanOf)
    local rows = {}
    for key, char in pairs(characters) do
        local server, name = ns.KeyParts(key)
        if server and type(char) == "table" and (char == own or char.time ~= nil) then
            local row = { key = key, server = server, name = name, char = char, own = char == own,
                time = type(char.time) == "number" and char.time or 0 }
            row.stale = not row.own and ns.NeedsLogin(char)
            if not row.stale then
                row.status = ns.StatusOf(char, SettingsOf(name, row.own))
                row.plan, row.info = PlanOf(key)
            end
            rows[#rows + 1] = row
        end
    end
    table_sort(rows, function(a, b)
        if a.own ~= b.own then
            return a.own
        elseif a.time ~= b.time then
            return a.time > b.time
        end
        return a.key < b.key
    end)
    return rows
end

-- "2 days ago", "5 h ago", "under 1 h ago"; "?" for one that was never read
function ns.SeenText(time, now)
    local age = math_max(0, now - time)
    if time == 0 then
        return "?"
    elseif age < HOUR then
        return L.SEEN_NOW
    elseif age < DAY then
        return string_format(L.SEEN_HOURS, math_floor(age / HOUR))
    end
    local days = math_floor(age / DAY)
    return string_format(days == 1 and L.SEEN_DAY or L.SEEN_DAYS, days)
end

-- What is nearly full by the numbers saved, one text each: "Honor nearly full: 22,500 of 25,000", "Arathi Basin marks
-- nearly full: 28 of 30"
function ns.CharacterWarnings(status)
    local list = {}
    if status.honorFull then
        list[1] = string_format(L.CHARACTERS_HONOR_FULL, ns.Thousands(status.honor), ns.Thousands(status.honorCap))
    end
    for _, mark in ipairs(status.marks) do
        if mark.full then
            list[#list + 1] = string_format(L.CHARACTERS_MARKS_FULL, L.BATTLEGROUNDS[mark.battleground], mark.held,
                ns.MAX_MARKS)
        end
    end
    return list
end

-- The texts of a row: { seen, honor, honorOf, honorFull, marks = { { text, full }, ... }, rank, points, aim = what its
-- plan would get next (ns.StepToDo), left = what is missing for that, values = the weights, for one that may use a Pawn scale }. A part that
-- is not known is nil. name gives an item's name
function ns.CharacterCells(row, now, name)
    local cells = { seen = row.own and L.SEEN_PLAYED or ns.SeenText(row.time, now), marks = {} }
    if row.stale then
        cells.left = L.CHARACTERS_LOG_IN
        return cells
    end
    local status, rank = row.status, row.status.rank
    cells.honor, cells.honorFull = status.honor and ns.Thousands(status.honor) or "?", status.honorFull
    if (status.honorCap or 0) > 0 then
        cells.honorOf = string_format(L.CHARACTERS_OF, ns.Thousands(status.honorCap))
    end
    for i, mark in ipairs(status.marks) do
        cells.marks[i] = { text = mark.count, full = mark.full }
    end
    cells.rank = rank and string_format(L.WINDOW_ROW_RANK, rank.level) or "?"
    if rank and (rank.needed or 0) > 0 then
        cells.points = string_format(L.WINDOW_NEEDS, ns.Thousands(rank.points), ns.Thousands(rank.needed))
    elseif rank then
        cells.points = ns.Thousands(rank.total)
    end
    local aim = row.plan and ns.StepToDo(row.plan)
    if aim then
        cells.aim = ns.ItemsText(aim, name)
        -- without context.play it is what is missing, not the games that takes
        cells.left = ns.ShortLine(aim, {})
    elseif row.plan then
        cells.left = row.info.loading > 0 and L.CHARACTERS_LOADING or L.CHARACTERS_NO_AIM
    end
    if row.plan and not row.own and row.info.weights.mayUsePawn then
        cells.values = string_format(L.CHARACTERS_WEIGHTS, row.info.weights.text)
    end
    return cells
end

-- The lines of a row's tooltip below the character's name: { { text, warn = it is a warning }, ... }. who: its level,
-- class and faction
function ns.CharacterTip(row, cells, who)
    local lines = {}
    local function Add(text, warn)
        lines[#lines + 1] = { text = text, warn = warn }
    end
    Add(who)
    Add(string_format(L.CHARACTERS_SEEN, cells.seen))
    if row.stale then
        Add(L.CHARACTERS_LOG_IN_TIP, true)
        Add(L.CHARACTERS_CLICK_FORGET)
        return lines
    end
    for _, text in ipairs(ns.CharacterWarnings(row.status)) do
        Add(text, true)
    end
    if cells.aim then
        Add(string_format(L.LINE_PAY, cells.aim, cells.left))
    elseif cells.left then
        Add(cells.left)
    end
    if cells.values then
        Add(string_format(L.CHARACTERS_WEIGHTS_TIP, row.info.weights.text))
    end
    Add(row.own and L.CHARACTERS_CLICK_OWN or L.CHARACTERS_CLICK)
    return lines
end

--------------------------------------------------------------------------------
-- Forgetting one
--------------------------------------------------------------------------------

-- Take a character out of the saved data, its games with it; true when it was there. Not the one that is played (own):
-- the next reading would write it again
function ns.ForgetCharacter(characters, key, own)
    if characters[key] == nil or characters[key] == own then
        return false
    end
    characters[key] = nil
    return true
end

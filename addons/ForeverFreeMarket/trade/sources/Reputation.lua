local _, FM = ...

-- Reputation: the standing a pattern asks for, yours as numbers, and the route of turn-ins to it
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local string_find = string.find
local string_match = string.match

local patternCache, PatternSpell, ItemCached = TS.patternCache, TS.PatternSpell, TS.ItemCached

---------------------------------------------------------------- reputation a pattern asks for (FRV-246)
-- A recipe still to learn whose pattern needs a standing with a faction (the Azure patterns Kirin Tor Friendly, the
-- Warbear ones Timbermaw Hold): the pattern's own tooltip line, the client's ITEM_REQ_REPUTATION ("Requires %s - %s",
-- the faction, then the standing), read like the specialization (FRV-110): a vendor pattern's lines that
-- ForeverArtisan_Contacts saved (route.repReq), else the client's tooltip of the pattern item
-- (C_TooltipInfo.GetItemByID), kept per pattern once read; nothing is guessed while the client has not loaded the item
-- (asked for then). At the merchant the client
-- writes "Requires Friendly with this faction." (the vendor's own faction, not named): route.rep marks it, and the
-- pattern's own tooltip names the faction. Only the lines after "Use: Teaches you how to ..." are the pattern's own
-- (before it are the made item's). The character's standing comes from its faction list (C_Reputation), read again
-- after every UPDATE_FACTION. The row tooltips show it (FM.CraftRep, ui/table/Tooltips.lua)
local STANDING_ENGLISH = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- A standing's name as the client writes it (FACTION_STANDING_LABEL1 to 8), the English one without it
function FM.StandingName(standing)
    local name = _G["FACTION_STANDING_LABEL" .. tostring(standing)]
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
    return STANDING_ENGLISH[standing] or tostring(standing)
end

-- A standing's number (1 Hated to 8 Exalted) from its name: the client's (and its female form), else the English one
local function StandingOf(text)
    for i = 1, 8 do
        local female = _G["FACTION_STANDING_LABEL" .. i .. "_FEMALE"]
        if text == FM.StandingName(i) or text == STANDING_ENGLISH[i] or (type(female) == "string" and text == female) then
            return i
        end
    end
    return nil
end

-- The faction's name and the standing's a line gives by ITEM_REQ_REPUTATION; by the English "Requires %s - %s" when the
-- client's has no two values. The Russian one names the standing first, by positions (FRV-909)
local repPattern, standingFirst
local function RepOfFormat(text)
    if not repPattern then
        local pattern, order = FM.FormatPattern(ITEM_REQ_REPUTATION)
        if not pattern or #order ~= 2 then pattern, order = FM.FormatPattern("Requires %s - %s") end
        repPattern, standingFirst = pattern, order[1] == 2
    end
    local first, second = string_match(text, repPattern)
    if standingFirst then return second, first end
    return first, second
end

-- A faction's name in the client's language (C_Reputation.GetFactionDataByID, as your standings are named); nil while the
-- client does not tell it
local function FactionName(factionID)
    local name = patternCache.factions[factionID]
    local api = C_Reputation and C_Reputation.GetFactionDataByID
    if not name and api then
        local ok, d = pcall(api, factionID)
        local read = ok and type(d) == "table" and d.name
        if type(read) == "string" and read ~= "" and not FM.IsSecret(read) then
            name = read
            patternCache.factions[factionID] = read
        end
    end
    return name
end

-- The reputation one line asks for: the faction's name and the standing (1 to 8); false and the standing for the
-- merchant's "Requires Friendly with this faction." or "You must be Friendly with this faction."; nil for another line. A vendor's own condition names the faction in
-- a sentence, "You must be Honored with the Magram Clan Centaur." (Gorhak's recipes for Carved Centaur Totems, FRV-533):
-- true as the third value, another vendor of the same pattern may not ask for it. Both sentences come from a table of the
-- client's that no global string holds, so in another language they are known by their whole text
-- (trade/sources/RepSentences.lua, FRV-909); one whose faction the client does not name yet is a line without a faction
local function RepOfLine(text)
    if type(text) ~= "string" or FM.IsSecret(text) then return nil end
    local faction, standingText = RepOfFormat(text)
    local standing = standingText and StandingOf(standingText)
    if standing then return faction, standing end
    local sentence = TS.REP_SENTENCES[text]
    if type(sentence) == "number" then return false, sentence end
    if sentence then
        local name = FactionName(sentence[2])
        return name or false, sentence[1], name ~= nil or nil
    end
    standingText = string_match(text, "^Requires (.+) with this faction%.?$")
    standing = standingText and StandingOf(standingText)
    if standing then return false, standing end
    standingText, faction = string_match(text, "^You must be (.+) with (.-)%.?$")
    standing = standingText and StandingOf(standingText)
    if standing and faction == "this faction" then return false, standing end -- (the vendor's own, FRV-1234)
    if standing and faction ~= "" then return (faction:gsub("^the ", "")), standing, true end
    return nil
end

-- The reputation a pattern's lines ask for, after its "Use: Teaches you how to ..." line when they have one:
-- { faction, standing }, with vendor = true for a vendor's own condition; or nil and the standing of a line that names
-- no faction
local function RepOfLines(lines)
    local from = 1
    for i, text in ipairs(lines) do
        if type(text) == "string" and not FM.IsSecret(text) and string_find(text, "^Use: Teaches you how to ") then
            from = i + 1
            break
        end
    end
    local unnamed
    for i = from, #lines do
        local faction, standing, vendor = RepOfLine(lines[i])
        if faction then return { faction = faction, standing = standing, vendor = vendor } end
        if faction == false then unnamed = unnamed or standing end
    end
    return nil, unnamed
end
FM.RepOfLines = RepOfLines -- for the tests

-- The reputation a pattern item asks for by the client's data (FM.PATTERN_REP, FRV-458): { faction, standing } with the
-- faction's name in the client's language (FactionName), and true when
-- the data has one; nil and true while the client does not name its faction; nil and false for none or an item the
-- data does not have
local function DataRep(id)
    local packed = FM.PATTERN_REP and FM.PATTERN_REP[tonumber(id) or -1]
    if type(packed) ~= "number" then return nil, false end
    local factionID, standing = math.floor(packed / 10), packed % 10
    local name = FactionName(factionID)
    if not name then return nil, true end
    return { faction = name, standing = standing }, true
end

-- The reputation a pattern item asks for: the client's data by item ID (DataRep, FRV-458; false for a pattern the data
-- has without one), else the client's tooltip of it: { faction, standing }, false for none (its tooltip is loaded: it
-- has its "Use: Teaches you how to" line, or the client holds the item's data), nil while the client has not loaded it
-- (asked for)
local patternReps = {}
-- Reads it from the tooltip into patternReps[key] (FM.AwaitAnswer): true when it asks for one, false for none, nil while
-- the client has not loaded it. hasRep: the data says it asks for one it does not name, so a tooltip without it is no none
local function RepCame(id, key)
    local _, hasRep = DataRep(key)
    local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
    local lines, loaded = {}, false
    if ok and type(data) == "table" and type(data.lines) == "table" then
        for i, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) ~= "string" or FM.IsSecret(text) then text = "" end
            lines[i] = text
            if string_find(text, "^Use: Teaches you how to ") then loaded = true end
        end
        if lines[1] and ItemCached(id) then loaded = true end
    end
    local rep = RepOfLines(lines)
    -- a loaded tooltip without the line is none, unless the data says the pattern asks for one (not known yet then)
    if rep or (loaded and not hasRep) then patternReps[key] = rep or false end
    if rep then return true end
    if loaded then return false end
    return nil
end
local function PatternRep(key)
    local cached = patternReps[key]
    if cached ~= nil then return cached end
    local dataRep, hasRep = DataRep(key)
    if dataRep or (not hasRep and PatternSpell(key)) then
        patternReps[key] = dataRep or false
        return patternReps[key]
    end
    local id = tonumber(key)
    if not (id and C_TooltipInfo and C_TooltipInfo.GetItemByID) or FM.Answered(id, RepCame, key) then return nil end
    if RepCame(id, key) == nil then
        FM.AwaitAnswer(id, RepCame, key)
        FM.LoadItemData(id)
    end
    return patternReps[key]
end

-- The reputation a recipe still to learn asks for: { faction, standing } from a vendor pattern's saved lines, else from
-- the tooltip of any pattern item a way to learn it names (vendor, AH, a vendor not visited yet); nil for none or not
-- known yet, and true as the second value when a vendor's lines say it needs one without naming the faction. A vendor's
-- own condition (repReq.vendor) is the recipe's only when every way to learn it asks for one
function FM.CraftRep(craft)
    if type(craft) ~= "table" or craft.learned ~= false then return nil end
    local routes = craft.learnAll or craft.learn or {}
    local unnamed = false
    local ofVendors, free = nil, false
    for _, route in ipairs(routes) do
        local rep = route.repReq
        if rep and not rep.vendor then return rep end
        if rep then ofVendors = ofVendors or rep else free = true end
        if route.rep and not rep then unnamed = true end
    end
    if ofVendors and not free then return ofVendors end
    for _, route in ipairs(routes) do
        local key = route.pattern or (route.kind == "ah" and route.key) or nil
        local rep = key and PatternRep(key)
        if rep then return rep end
    end
    return nil, unnamed
end

-- The character's standing per faction name (1 Hated to 8 Exalted) from its faction list, nil until asked after an
-- UPDATE_FACTION. A faction under a header collapsed in the Reputation window is not in the list: one seen before this
-- session is asked by its ID (C_Reputation.GetFactionDataByID), else repHidden says a collapsed header may hold it
local standings, repHidden = nil, false
local factionIDs = {}
local function ReadStandings()
    standings, repHidden = {}, false
    local api = C_Reputation
    if not (api and api.GetNumFactions and api.GetFactionDataByIndex) then return end
    local ok, count = pcall(api.GetNumFactions)
    if not ok or FM.IsSecret(count) or type(count) ~= "number" then return end
    for i = 1, count do
        local okData, d = pcall(api.GetFactionDataByIndex, i)
        if okData and type(d) == "table" and not (FM.IsSecret(d.name) or FM.IsSecret(d.reaction) or FM.IsSecret(d.factionID)
            or FM.IsSecret(d.isHeader) or FM.IsSecret(d.isCollapsed) or FM.IsSecret(d.isHeaderWithRep)) then
            if d.isHeader and d.isCollapsed then repHidden = true end
            if type(d.name) == "string" and type(d.reaction) == "number" and (not d.isHeader or d.isHeaderWithRep) then
                standings[d.name] = d.reaction
                if type(d.factionID) == "number" then factionIDs[d.name] = d.factionID end
            end
        end
    end
    if not api.GetFactionDataByID then return end
    for name, factionID in pairs(factionIDs) do
        if not standings[name] then
            local okID, d = pcall(api.GetFactionDataByID, factionID)
            local reaction = okID and type(d) == "table" and d.reaction
            if type(reaction) == "number" and not FM.IsSecret(reaction) then standings[name] = reaction end
        end
    end
end
-- Your standings in one text ("Timbermaw Hold=5,..."), to tell a new standing from a gain inside the same one
local function StandingSignature()
    local names = {}
    for name in pairs(standings or {}) do names[#names + 1] = name end
    table.sort(names)
    for i, name in ipairs(names) do names[i] = name .. "=" .. tostring(standings[name]) end
    return table.concat(names, ",") .. (repHidden and ";hidden" or "")
end

---------------------------------------------------------------- the standing as numbers (FRV-509)
-- A reputation route (FM.RepRoute below, the turn-ins of trade/RepRouteData.lua) needs how much reputation is still
-- missing, not only the standing's name: C_Reputation.GetFactionDataByID gives the value (currentStanding) and the
-- current standing's thresholds, the three numbers Camelot's reputation frame draws a faction's bar from
-- (docs/forever-api-notes.md, Reputation). Read per faction for the logged-in character, kept for the session and
-- dropped on UPDATE_FACTION like the standings above, and saved per character (R.standings[char][factionID] = value,
-- written when a read differs) so another character's recipe (FRV-12) counts from that character's standing as last
-- seen; nothing saved for a character = no numbers for it. A missing table reads as empty
local progress = {} -- [factionID] = { standing, value } of the logged-in character, false when it cannot be read
local valueCounted = {} -- [factionID] = the value the rows of now have, false when it could not be read (FRV-1216)
local DIPLOMAT_PCT = 2 -- the Legacy perk Diplomat: +2% reputation per rank (trade/Legacy.lua)

-- A plain number from the API, nil for a secret or anything else
local function PlainNumber(value)
    if FM.IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

-- The standing (1 to 8) a reputation value is in, by FM.REP_START
local function StandingOfValue(value)
    local standing = 1
    for s = 1, 8 do
        if value >= FM.REP_START[s] then standing = s end
    end
    return standing
end

-- The logged-in character's standing and value with a faction from the client; nil when a field is missing or secret,
-- or when the client's thresholds of the standing are not FM.REP_START's (another scale: no numbers, never an error)
local function ReadProgress(factionID)
    local api = C_Reputation and C_Reputation.GetFactionDataByID
    if not (api and FM.REP_START) then return nil end
    local ok, d = pcall(api, factionID)
    if not ok or FM.IsSecret(d) or type(d) ~= "table" then return nil end
    local reaction, value = PlainNumber(d.reaction), PlainNumber(d.currentStanding)
    local low, high = PlainNumber(d.currentReactionThreshold), PlainNumber(d.nextReactionThreshold)
    if not (reaction and value and low and high) then return nil end
    local start, nextStart = FM.REP_START[reaction], FM.REP_START[reaction + 1]
    if not start or low ~= start or (nextStart and high ~= nextStart) then return nil end
    if value < low or (nextStart and value >= high) then return nil end
    return reaction, value
end

-- Keeps the logged-in character's value with a faction in the realm's data when it differs from the saved one
local function SaveStanding(factionID, value)
    local r = FM.R and FM.R()
    local me = FM.PlayerName and FM.PlayerName()
    if not r or type(me) ~= "string" or me == "" or me == "?" then return end
    if type(r.standings) ~= "table" then r.standings = {} end
    local mine = r.standings[me]
    if type(mine) ~= "table" then
        mine = {}
        r.standings[me] = mine
    end
    if mine[factionID] ~= value then mine[factionID] = value end
end

-- Whether a character key is the logged-in character's (nil: the logged-in one)
local function IsMe(char)
    return char == nil or char == (FM.PlayerName and FM.PlayerName())
end

-- A character's standing with a faction as numbers: { standing = 1 to 8, value = the reputation value, saved = true for
-- another character's saved reading }; the logged-in character's from the client (kept per session), another's from its
-- saved value. nil when there are no numbers. Read only: the table is shared
function FM.RepProgress(factionID, char)
    factionID = tonumber(factionID)
    if not (factionID and FM.REP_START) then return nil end
    if IsMe(char) then
        local cached = progress[factionID]
        if cached == nil then
            local standing, value = ReadProgress(factionID)
            cached = standing and { standing = standing, value = value } or false
            progress[factionID] = cached
            if valueCounted[factionID] == nil then valueCounted[factionID] = cached and value or false end
            if cached then SaveStanding(factionID, value) end
        end
        return cached or nil
    end
    local r = FM.R and FM.R()
    local saved = r and type(r.standings) == "table" and r.standings[char]
    local value = type(saved) == "table" and saved[factionID]
    if type(value) ~= "number" then return nil end
    return { standing = StandingOfValue(value), value = value, saved = true }
end

-- The reputation missing from a standing's numbers (FM.RepProgress) to a standing: FM.REP_START[standing] - value, 0
-- when it is reached
function FM.RepMissing(now, standing)
    local target = FM.REP_START and FM.REP_START[standing]
    if type(now) ~= "table" or type(now.value) ~= "number" or not target then return nil end
    return math.max(0, target - now.value)
end

-- The reputation one turn-in gives a character: rep raised by its Legacy perk Diplomat (2% per rank; the logged-in
-- character's rank now, another's newest saved one), rounded down until the game shows otherwise. The client's tables
-- hold no racial reputation bonus on Forever
function FM.RepGain(rep, char)
    local rank
    if IsMe(char) then
        rank = FM.LegacyRankNow and FM.LegacyRankNow("diplomat") or 0
    else
        rank = FM.LegacyRankAt and FM.LegacyRankAt(char, "diplomat") or 0
    end
    -- in whole numbers: 100 x 106 / 100 is exactly 106
    return math.floor((rep or 0) * (100 + DIPLOMAT_PCT * (rank or 0)) / 100)
end

-- The factionID of FM.REP_ROUTES a faction's name (as a requirement names it) belongs to: the faction list's own IDs
-- first, else the client's name of each route faction (C_Reputation.GetFactionDataByID), else its English name
function FM.RepFactionID(name)
    if type(name) ~= "string" or name == "" or not FM.REP_ROUTES then return nil end
    local known = factionIDs[name]
    if known and FM.REP_ROUTES[known] then return known end
    local api = C_Reputation and C_Reputation.GetFactionDataByID
    for factionID, def in pairs(FM.REP_ROUTES) do
        local client = patternCache.factions[factionID]
        if not client and api then
            local ok, d = pcall(api, factionID)
            local read = ok and type(d) == "table" and d.name
            if type(read) == "string" and read ~= "" and not FM.IsSecret(read) then
                client = read
                patternCache.factions[factionID] = read
            end
        end
        if client == name or def.name == name then return factionID end
    end
    return nil
end

-- Units of an item a route's character holds: the logged-in one's bags, bank and mail (FM.Owned + FM.InMail), another
-- character's as last read (FM.OtherCharsStock)
local function UnitsHeld(key, char)
    if IsMe(char) then
        return (FM.Owned and FM.Owned(key) or 0) + (FM.InMail and FM.InMail(key) or 0)
    end
    for _, c in ipairs(FM.OtherCharsStock and FM.OtherCharsStock(key) or {}) do
        if c.char == char then return c.all or 0 end
    end
    return 0
end

FM.UnitsHeldBy = UnitsHeld -- trade/calc/Learn.lua

-- What a pass's rows asked of your stock (FRV-767): the turn-ins of their reputation routes are all they read of it, so
-- only a change of one of those makes the rows anew. FM.AskHeld(into): from now on each question is written there,
-- into["<character>|<item key>"] = the units, false when two answers differed; nil: no pass asks any more
local asked
function FM.AskHeld(into)
    asked = into
end

local function HeldFor(key, char)
    local n = UnitsHeld(key, char)
    if asked then
        local id = (char or "") .. "|" .. tostring(key)
        if asked[id] == nil then asked[id] = n elseif asked[id] ~= n then asked[id] = false end
    end
    return n
end

-- Whether every one of those questions has the same answer now
function FM.HeldAsAsked(was)
    for id, n in pairs(was) do
        local char, key = string.match(id, "^(.-)|(.*)$")
        if UnitsHeld(key, char ~= "" and char or nil) ~= n then return false end
    end
    return true
end

-- Whether the logged-in character has still to do a row's one-time first turn-in (C_QuestLog.IsQuestFlaggedCompleted);
-- another character's is not known: no first turn-in counted for it
local function FirstOpen(row, char)
    if not (IsMe(char) and type(row.first) == "table" and row.first.quest) then return false end
    local api = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    if not api then return false end
    local ok, done = pcall(api, row.first.quest)
    if not ok or FM.IsSecret(done) then return false end
    return done == false
end

-- Buys n units up a ladder of others' auctions ({ { unit, qty }, ... }, cheapest first) after the first skip units:
-- what they cost, the price it reaches (top), the units the ladder does not hold (short, counted at top) and the units
-- listed in all
local function WalkLadder(ladder, n, skip)
    local cost, top, listed = 0, nil, 0
    for _, level in ipairs(ladder) do listed = listed + level[2] end
    for _, level in ipairs(ladder) do
        if n <= 0 then break end
        local q = level[2]
        if skip >= q then
            skip = skip - q
        else
            q = q - skip
            skip = 0
            local take = math.min(q, n)
            cost = cost + take * level[1]
            top = level[1]
            n = n - take
        end
    end
    -- more than the AH lists: the rest at the dearest price seen
    local short = 0
    if n > 0 then
        top = top or (ladder[#ladder] and ladder[#ladder][1])
        short = n
        cost = cost + n * (top or 0)
    end
    return cost, top, short, listed
end

-- The route that buys a standing (FRV-509): rep = { faction, standing } as FM.CraftRep gives it, char = the character
-- (nil: the logged-in one), view = the prices to walk (a Calc view, Get(key).ladder = others' auctions; nil: the newest
-- snapshot's). nil when the standing is met, the faction has no turn-ins, the character's standing has no numbers, or
-- no turn-in item is on the AH. Else { faction (ID), factionName, standing (the one bought), char, now (FM.RepProgress),
-- missing, reached (the value after the turn-ins), steps, cost, turnIns, buy, confirmed, level }. A step is one row of
-- the table: from the value where it starts, the row known to count there that is cheapest per reputation point (its
-- cheapest listing), up to its end or the standing; where no row is known to count, the cheapest row anyway (the step
-- is then not confirmed) up to where one starts. Per step: { row, item, per, gain, turnIns (a first turn-in not done
-- yet, for the logged-in character, is one of them: first), units, held, buy, cost, top, short, listed, cheapest (buy
-- at the cheapest price), inRange, confirmed, from, to }; two steps of the same row one after the other are one
function FM.RepRoute(rep, char, view)
    if type(rep) ~= "table" or not FM.REP_ROUTES or not FM.REP_START then return nil end
    local target = FM.REP_START[rep.standing]
    local factionID = FM.RepFactionID(rep.faction)
    local def = factionID and FM.REP_ROUTES[factionID]
    if not (target and def and def[1]) then return nil end
    local now = FM.RepProgress(factionID, char)
    if not now or now.value >= target then return nil end
    if not view then
        local r = FM.R and FM.R()
        view = r and FM.FpView and FM.FpView(r.last)
    end
    if not view then return nil end
    -- the rows whose item others list now, each with its cheapest price per reputation point
    local usable = {}
    for _, row in ipairs(def) do
        local p = view.Get(row.item)
        local ladder = p and p.ladder
        local gain = FM.RepGain(row.rep, char)
        if type(ladder) == "table" and ladder[1] and gain > 0 then
            usable[#usable + 1] = { row = row, ladder = ladder, gain = gain, perPoint = ladder[1][1] * row.per / gain }
        end
    end
    if not usable[1] then return nil end
    local steps, cur, firstDone = {}, now.value, {}
    for _ = 1, 20 do
        if cur >= target then break end
        local best, inRange, stop = nil, false, target
        for _, u in ipairs(usable) do
            local r = u.row
            if (not r.from or cur >= r.from) and (not r.to or cur < r.to) and (not best or u.perPoint < best.perPoint) then
                best = u
            end
        end
        if best then
            inRange = true
            if best.row.to and best.row.to < stop then stop = best.row.to end
        else
            -- no row known to count here: the cheapest one, up to where a row starts to count
            for _, u in ipairs(usable) do
                if not best or u.perPoint < best.perPoint then best = u end
                if u.row.from and u.row.from > cur and u.row.from < stop then stop = u.row.from end
            end
        end
        local turnIns, reached, first = 0, cur, false
        if not firstDone[best.row] and FirstOpen(best.row, char) then
            firstDone[best.row], first = true, true
            turnIns, reached = 1, reached + FM.RepGain(best.row.first.rep, char)
        end
        if reached < stop then
            local n = math.ceil((stop - reached) / best.gain)
            turnIns, reached = turnIns + n, reached + n * best.gain
        end
        local last = steps[#steps]
        if last and last.row == best.row then
            last.turnIns, last.to = last.turnIns + turnIns, reached
            last.inRange = last.inRange and inRange
            last.first = last.first or first
        else
            steps[#steps + 1] = { row = best.row, item = best.row.item, per = best.row.per, gain = best.gain,
                ladder = best.ladder, turnIns = turnIns, inRange = inRange, first = first, from = cur, to = reached }
        end
        cur = reached
    end
    if cur < target then return nil end
    -- what each step buys: its units less what the character holds, up the ladder after what a step before it took
    local route = { faction = factionID, factionName = rep.faction, standing = rep.standing, now = now, char = char,
        missing = target - now.value, reached = cur, steps = steps, cost = 0, turnIns = 0, buy = 0, confirmed = true,
        level = 0 }
    local heldLeft, taken = {}, {}
    for _, s in ipairs(steps) do
        s.units = s.turnIns * s.per
        if heldLeft[s.item] == nil then heldLeft[s.item] = HeldFor(s.item, char) end
        s.held = math.min(heldLeft[s.item], s.units)
        heldLeft[s.item] = heldLeft[s.item] - s.held
        s.buy = s.units - s.held
        s.cost, s.top, s.short, s.listed = WalkLadder(s.ladder, s.buy, taken[s.item] or 0)
        taken[s.item] = (taken[s.item] or 0) + s.buy
        s.cheapest = s.buy * s.ladder[1][1]
        s.ladder = nil
        s.confirmed = s.row.confirmed == true and s.inRange
        route.cost = route.cost + s.cost
        route.turnIns = route.turnIns + s.turnIns
        route.buy = route.buy + s.buy
        if not s.confirmed then route.confirmed = false end
        if (s.row.level or 0) > route.level then route.level = s.row.level end
    end
    return route
end

-- A new standing (FRV-325): the recipes "Over reputation level" leaves out come back, or go, without a /reload. A
-- moment after UPDATE_FACTION the list is read again, and when a standing differs from the one the last check saw (not a
-- gain inside the same standing: that fires on every kill), an automatic pass like a skill-up's (SkillChanged): the
-- rows, the plan and the tooltips follow, a held plan stays held. At most one check every REP_GAP seconds. The numbers
-- of the route factions (FRV-509) are read again then too, so the saved ones follow every gain
local REP_SETTLE, REP_GAP = 1, 10
local repPending, repCheckedAt, repSig = false, nil, nil
local repCounted -- your standings as the rows of now have them (StandingSignature)
-- What the rows are made of (FRV-565, FRV-1216): FM.reputationVersion rises when a standing changed, or a faction's value
-- that was asked for (FM.RepProgress: a route's, how far it is). The event alone tells neither: it also comes with nothing
-- changed. repMovedAt: when the last one came, nil once its numbers were read; repAsks: signatures made until then
FM.reputationVersion = 0
local repAsks, repMovedAt = 0, nil

-- Reads your standings and values again after an event, and counts a change
local function LookAtReputation()
    if repMovedAt and GetTime() - repMovedAt >= REP_SETTLE then repMovedAt = nil end
    progress = {}
    ReadStandings()
    local sig, moved = StandingSignature(), false
    if repSig == nil then repSig = sig end
    if repCounted ~= nil and repCounted ~= sig then moved = true end
    repCounted = sig
    for factionID in pairs(FM.REP_ROUTES or {}) do FM.RepProgress(factionID) end -- (the saved ones follow)
    for factionID, before in pairs(valueCounted) do
        local now = FM.RepProgress(factionID)
        now = now and now.value or false
        if now ~= before then
            valueCounted[factionID] = now
            moved = true
        end
    end
    if moved then FM.reputationVersion = FM.reputationVersion + 1 end
end

-- The version for a signature of the rows. In the moment between an event and the read of what it brought it is like no
-- other: nothing made then or before counts as unchanged
function FM.ReputationVersion()
    if repMovedAt then
        if GetTime() - repMovedAt < REP_SETTLE then
            repAsks = repAsks + 1
            return FM.reputationVersion .. "?" .. repAsks
        end
        LookAtReputation()
    end
    return FM.reputationVersion
end

FM.On("UPDATE_FACTION", function()
    standings = nil
    progress = {}
    repMovedAt = GetTime()
    if repPending then return end
    repPending = true
    local wait, now = REP_SETTLE, GetTime()
    if repCheckedAt and now - repCheckedAt < REP_GAP then wait = math.max(wait, REP_GAP - (now - repCheckedAt)) end
    C_Timer.After(wait, function()
        repPending = false
        repCheckedAt = GetTime()
        local before = repSig
        LookAtReputation()
        local sig = StandingSignature()
        repSig = sig
        if before == nil or sig == before then return end
        if FM.DataMoved then FM.DataMoved("reputation") end
    end)
end)

-- Your standing with a faction (1 to 8), nil when your list does not have it; and true when a collapsed header of your
-- Reputation window may hide it
function FM.FactionStanding(name)
    if not standings then
        ReadStandings()
        -- the first reading is what the passes until the next change used
        if repSig == nil then repSig = StandingSignature() end
        if repCounted == nil then repCounted = StandingSignature() end
    end
    return standings[name], repHidden
end

-- Where you stand against a reputation asked for ({ faction, standing }): met, your standing (nil when your list does
-- not have it) and true when a collapsed header may hide it. The one rule of the FRV-246 tooltip line and of "Over
-- reputation level" (FRV-325): met only when your list holds the faction at the standing asked or above
function FM.RepMet(rep)
    -- another character's requirement (FRV-12, rep.who): its standings are not read, so never met
    if rep.who then return false, nil, false end
    local have, hidden = FM.FactionStanding(rep.faction)
    return (have and have >= rep.standing) and true or false, have, hidden
end

-- A reputation asked for, as the filter's texts name it: "Honored with Timbermaw Hold (you are Friendly)"
function FM.RepNeedText(rep)
    local _, have, hidden = FM.RepMet(rep)
    local you
    if rep.who then
        you = tostring(rep.who) .. "'s standing is not known"
    elseif have then
        you = "you are " .. FM.StandingName(have)
    elseif hidden then
        you = "your standing is not known: expand every header of your Reputation window"
    else
        you = "you have no standing yet"
    end
    return FM.StandingName(rep.standing) .. " with " .. tostring(rep.faction) .. " (" .. you .. ")"
end

-- The reputation one way to learn a recipe asks for (FRV-325): its own saved lines (a vendor pattern's route.repReq),
-- else the tooltip of the pattern item it names (a vendor's, the AH's); a pattern on the AH that is the same item as a
-- vendor's whose lines named one asks the same (the requirement is the item's own line). nil for none or not known yet
-- (nothing guessed: the pattern item not loaded); a trainer asks for none
local function RouteRep(craft, route)
    if route.repReq then return route.repReq end
    local key = route.pattern or (route.kind == "ah" and route.key) or nil
    if not key then return nil end
    for _, other in ipairs(craft.learnAll or craft.learn or {}) do
        -- the same pattern item on the AH stays locked: the reputation is the item's own, learning it asks for it too
        -- (a vendor's own condition is only that vendor's, FRV-533)
        if other.repReq and not other.repReq.vendor and other.pattern == key then return other.repReq end
    end
    return PatternRep(key) or nil
end

-- The reputation a way to learn a recipe asks for when you do not have it, else nil. Another character's recipe
-- (FRV-12): that character's standings are not read, so any requirement counts as not had, a copy naming it (who)
function FM.RouteRepLocked(craft, route)
    if type(craft) ~= "table" or type(route) ~= "table" then return nil end
    local rep = RouteRep(craft, route)
    if rep and craft.other then return FM.RepFor(craft, rep) end
    if rep and not FM.RepMet(rep) then return rep end
    return nil
end

-- A reputation asked for, as another character's recipe asks it (FRV-12): a copy with who = that character, whose
-- standing ForeverFreeMarket does not know; the logged-in character's recipe returns it as it is
function FM.RepFor(craft, rep)
    local who = type(rep) == "table" and not rep.who and FM.CraftOtherChar(craft)
    if not who then return rep end
    return { faction = rep.faction, standing = rep.standing, who = who }
end

-- "Over reputation level" (FRV-325): a recipe still to learn whose every known way asks for a standing you do not have
-- returns the lowest of those requirements ({ faction, standing }); nil when no way is known, or one way asks for none,
-- for one you have or for one not known yet. A recipe with another way (another vendor, a pattern on the AH whose own
-- tooltip asks for none) is not over it: it is learned that way
function FM.RepLocked(craft)
    if type(craft) ~= "table" or craft.learned ~= false then return nil end
    local lowest
    for _, route in ipairs(craft.learnAll or craft.learn or {}) do
        local rep = FM.RouteRepLocked(craft, route)
        if not rep then return nil end
        if not lowest or rep.standing < lowest.standing then lowest = rep end
    end
    return lowest
end

-- "Exclude BoP" (Learn, FRV-1282): a recipe still to learn whose pattern only drops (craft.drop: no trainer, no vendor,
-- none on the AH) while every pattern item that teaches it binds when picked up (FM.PATTERN_BOP, trade/PatternData.lua).
-- Not one a quest gives (anybody can do it), nor one whose pattern's binding is not known
function FM.BopDrop(craft)
    if type(craft) ~= "table" or craft.learned ~= false or not craft.drop then return false end
    local bop = FM.PATTERN_BOP or {}
    for _, route in ipairs(craft.learnAll or craft.learn or {}) do
        if route.kind ~= "drop" or not (route.patterns and route.patterns[1]) then return false end
        if route.sources and route.sources.quest then return false end
        for _, id in ipairs(route.patterns) do
            if not bop[id] then return false end
        end
    end
    return true
end

-- Handed on to the files after this one
TS.RepOfLines, TS.DataRep, TS.UnitsHeld = RepOfLines, DataRep, UnitsHeld

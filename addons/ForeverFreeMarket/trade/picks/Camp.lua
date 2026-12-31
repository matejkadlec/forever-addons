local _, FM = ...

-- One camp station a character: which one the picks of a plan may use, and for how long
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local COUNT, EMPTY, M, Name = PP.COUNT, PP.EMPTY, PP.M, PP.Name
local ORANGE = PP.ORANGE

---------------------------------------------------------------- one camp station a character (FRV-952)
-- Every camp feature shares one cooldown of an hour (FM.CampCooldownLeft) and stands 15 minutes once placed, so what one
-- character crafts in one go can need at most one crafting station it has to place. A plan keeps to that:
--   * each character that crafts places one station for the plan (P.camp.at): the one of your own picks there (accepted,
--     frozen, added or with your number; Decide below), else the one whose picks together bring the most
--     (ChooseStations in FM.PlanPass), else the one the first pick that needs one brings with it
--   * a candidate that needs another one (campOut: why, FM.CampWhy) is no pick of the plan: "Also good, but out of scope"
--     says so, and only units of it you hold can be one, a Stock pick (FM.CampStock)
--   * while the character's cooldown runs none that needs a station it has not placed is one
--   * your own picks that need another one wait for it (FRV-1215, pick.waits): shown out of scope, still yours, with their
--     number, progress, materials and gold; they are back once their station can be placed and the first one's are done.
--     One pick that needs two stations itself stays, with FRV-523's note (FM.AddCampNotes)
-- FRV-1003: a material the plan would craft itself at a camp station counts as a pick's own recipe does (FM.CampMats): its
-- station is the plan's one, or the material is bought. FRV-1004: what the picks craft at one station, their materials too,
-- fits into the time it stands (FM.StationSeconds): yours first, which are never made smaller, then the plan's own.
-- Functions of FM, not locals: the one file's main chunk was at Lua 5.1's 200 locals until FRV-1069.
-- P.camp = { at = { [character] = station }, by = { [character] = the item of your pick that decided it }, left = the
-- cooldowns read, chosen, options = { [character] = the station chosen, all that gave a pick } (kept by later passes),
-- secs, ahead = { ["character@station"] = the seconds of crafting there of the picks so far, of your set picks still to
-- come }, wanted = { [character] = { [station] = true } } what the candidates' own recipes need }

-- The character that crafts it and the stations it would have to place (trade/sources/CraftStations.lua FM.CampToPlace)
function FM.CampNeeds(craft)
    if FM.CampToPlace then return FM.CampToPlace(craft) end
    return FM.PlayerName and FM.PlayerName() or "", EMPTY
end

-- The camp station a recipe is crafted at: the one of that name, else the first; nil for none (an entry of its stations)
function FM.CampStationOf(craft, name)
    for _, s in ipairs(type(craft) == "table" and type(craft.stations) == "table" and craft.stations or EMPTY) do
        if FM.IsCampStation and FM.IsCampStation(s) and (not name or s.name == name) then return s end
    end
    return nil
end

-- The recipe a plan can craft a material of a row by (its part), when that needs a camp station; else nil
function FM.CampPart(part)
    local made = part.src == "craft" and part or part.craftAlt
    return made and made.parts and FM.CampStationOf(made) and made or nil
end

-- The seconds of one craft: its cast and the gap after it, the usual cast where the client does not tell it
function FM.CampCast(craft) return FM.CraftSeconds and FM.CraftSeconds(craft) or COUNT.TIME.CAST end

-- Of picks that share a station with too little time for all: the one to leave out next (FRV-1049). Of a few the one
-- without which the others make the best group (First, Without: Groups' in trade/picks/Plan.lua), else, and with no group
-- left of them, the one that earns least a second there (slow): with many each try costs too much time
local FEW = 8
function FM.CampWorst(list, slow, First, Without)
    local worst, best = slow, nil
    for _, m in ipairs(#list <= FEW and list or EMPTY) do
        local group = First(Without(list, m))
        if group and (not best or group.rate > best) then worst, best = m, group.rate end
    end
    return worst
end

function FM.CampCostText(name, price)
    return string_format("%s (%s) would cost more than it saves", FM.StationName(name), M(price))
end

-- The camp features' cooldown of a character in this plan: its seconds, false for none
function FM.CampCooldown(who)
    local left = PP.P.camp.left
    if left[who] == nil then left[who] = FM.CampCooldownLeft and FM.CampCooldownLeft(who) or false end
    return left[who]
end

-- The camp stations a craft of the plan uses: its own recipe's and those of the materials it would craft itself (FRV-1003),
-- with the seconds left at each (FRV-1004). c: its candidate (nil: as the plan's own). A material is crafted at the station
-- its pick's own recipe needs, one that stands, or the plan's one; else it is bought, and only your own pick (soft) crafts
-- it all the same when nobody sells it. Returns { own = its recipe's station, of = { [material] = { name, cast } }, no =
-- { [material] = { station = why it is not crafted, gone = its character cannot place the station now } }, list = the
-- stations only its materials need: { s = FM.CraftStations' entry, craft, key = the first material, keys, more }, room = {
-- [station] = seconds } (nil: not limited, a pick that is held as it was planned), full = { [station] = how long it
-- stands }, others = { [station] = true } where other picks craft too, soft }
function FM.CampMats(row, c)
    local craft, camp, set = row.craft, PP.P.camp, c and c.set
    local who, names = FM.CampNeeds(craft)
    local carry = not set and c and FM.PicksCarry(c)
    local out = { of = {}, no = {}, list = {}, full = {}, others = {}, soft = set and not set.pin or false,
        room = not (set and set.pin or carry and carry.keep) and {} or nil }
    local function Room(s)
        if out.full[s.name] then return end
        local id = who .. "@" .. s.name
        local others = (camp.secs[id] or 0) + (set and 0 or camp.ahead[id] or 0)
        out.full[s.name] = FM.StationStandsText and FM.StationStandsText(s, craft.other) or ""
        out.others[s.name] = others > 0 or nil
        if out.room then out.room[s.name] = (FM.StationSeconds and FM.StationSeconds(s, craft.other) or math.huge) - others end
    end
    local own = FM.CampStationOf(craft, names[1])
    if own then
        out.own = own.name
        Room(own)
    end
    local brings, at = names[1], {}
    for _, part in ipairs(row.parts or EMPTY) do
        local made = FM.CampPart(part)
        if made then
            local place = (select(2, FM.CampNeeds(made)))
            local s = FM.CampStationOf(made, place[1])
            local mine = place[1] ~= nil and place[1] == names[1] and not place[2]
            local why, other, gone
            if place[1] then
                why, other = FM.CampWhy(made)
                -- (your own pick: it goes to that station anyway, one that waits for it once it is placed)
                if mine and (other or c and c.waits) then why, other = nil, nil end
                gone = why ~= nil or nil
                if not why and brings and place[1] ~= brings then
                    why = string_format("needs %s, this pick uses %s (1 hour shared cooldown)", FM.StationName(s.name),
                        FM.StationName(brings))
                end
                -- your number brings no station for a material while the plan's own picks need another
                for name in pairs(not why and out.soft and not mine and not camp.at[who] and camp.wanted[who] or EMPTY) do
                    if name ~= s.name and not camp.wanted[who][s.name] then
                        why = string_format("needs %s, the plan may use %s (1 hour shared cooldown)", FM.StationName(s.name),
                            FM.StationName(name))
                    end
                end
            end
            why = why or PP.P.campNo and PP.P.campNo[s.name]
            local forced = PP.P.campYes and PP.P.campYes[part.key] -- your own pick crafts it all the same
            if forced then why, gone = nil, nil end
            local m = at[s.name]
            if not why and not m and not (own and FM.CampStationOf(craft, s.name)) then
                m = { craft = made, key = part.key, keys = {} }
                for _, e in ipairs(FM.CraftStations(made, PP.P.toolsBought, not PP.P.ownStock)) do
                    if e.name == s.name then m.s = e end
                end
                local e = m.s
                if forced then
                    why = nil
                elseif e.gap > 0 and not e.learned then
                    why = "you miss the skill to place " .. FM.StationName(s.name)
                elseif e.own <= 0 and not e.placed and not PP.P.toolsBought[s.name] then
                    local price = FM.PicksStationPrice(e, made)
                    if not price and not e.learned then
                        why = string_format("needs %s: none is to be had now", FM.StationName(s.name))
                    elseif price and PP.P.campNo then
                        why = FM.CampCostText(s.name, price)
                    end
                end
                if not why then
                    at[s.name] = m
                    out.list[#out.list + 1] = m
                    if place[1] then brings = place[1] end
                end
            end
            if why then
                out.no[part.key] = { station = why, gone = gone }
            else
                out.of[part.key] = { name = s.name, cast = FM.CampCast(made) }
                if m then
                    m.more = next(m.keys) and true or nil
                    m.keys[part.key] = true
                end
                Room(s)
            end
        end
    end
    return out
end

-- The stations of a craft as its plan uses them: camp.secs = its crafting at each, in seconds ({ ["character@station"] },
-- pick.campSecs), and on the stations' entries, secs of its own crafts and crafts = { [material] = seconds }; one no
-- material is crafted at after all is taken out. Returns false when it would pay for such a one. Where its own crafts end with
-- the station's time and its materials took some of it, it is judged buying them too (P.campTry, EvaluateKind). Materials your
-- own pick crafted although their station does not fit: P.campForced
function FM.CampUsed(camp, plan, st, reasons, row)
    local crafted, of = plan.trial.crafted or EMPTY, {}
    for key in pairs(camp.no) do
        if (crafted[key] or 0) > 0 then
            PP.P.campForced = PP.P.campForced or {}
            PP.P.campForced[key] = true
        end
    end
    for key, m in pairs(camp.of) do
        local n = crafted[key] or 0
        if n > 0 then
            for _, part in ipairs(row.parts) do
                local made = part.key == key and FM.CampPart(part)
                if made then
                    of[m.name] = of[m.name] or {}
                    of[m.name][key] = n / (made.sure or made.makes or 1) * m.cast
                end
            end
        end
    end
    if plan.stop == "station" and camp.own and of[camp.own] then
        PP.P.campTry = PP.P.campTry or {}
        PP.P.campTry[camp.own] = camp.full[camp.own] .. ": no more crafts fit"
    end
    -- (the entries of the materials' stations are the last ones, and so are their lines)
    local mats = {}
    while st.list[1] and st.list[#st.list].mat do
        table.insert(mats, 1, table.remove(st.list))
        table.remove(reasons)
    end
    local rides = false
    for _, e in ipairs(mats) do
        if of[e.name] then
            st.list[#st.list + 1] = e
            reasons[#reasons + 1] = { "t", #st.list }
            rides = rides or e.how == "ride"
        elseif e.paid then
            return false
        end
        e.paid = nil
    end
    st.matRide = rides or nil
    local who = FM.CampNeeds(row.craft)
    camp.secs = {}
    for _, e in ipairs(st.list) do
        if FM.IsCampStation(e) then
            local secs = not e.mat and plan.runs * FM.CampCast(row.craft) or 0
            e.secs, e.crafts = secs > 0 and secs or nil, of[e.name]
            for _, n in pairs(of[e.name] or EMPTY) do secs = secs + n end
            camp.secs[who .. "@" .. e.name] = secs
        end
    end
    return true
end

-- What a pick takes of a station's time (FRV-1004), nil for none: { id = its character's station, runs = its crafts, each =
-- the seconds of one with its materials', left = what the plan's picks so far and yours still to come leave of the time }
function FM.CampTime(craft, pick, name)
    local id, runs = FM.CampNeeds(craft) .. "@" .. name, tonumber(pick.runs) or 0
    local s, secs = FM.CampStationOf(craft, name), pick.campSecs and pick.campSecs[id] or 0
    if not s or secs <= 0 or runs <= 0 or not FM.StationSeconds then return nil end
    return { id = id, runs = runs, each = secs / runs,
        left = math_max(0, FM.StationSeconds(s, craft.other) - (PP.P.camp.secs[id] or 0) - (PP.P.camp.ahead[id] or 0)) }
end

-- A pick's crafting at the camp stations joins the plan's (secs as pick.campSecs)
function FM.CampAdd(secs)
    local all = PP.P.camp.secs
    for id, n in pairs(type(secs) == "table" and secs or EMPTY) do all[id] = (all[id] or 0) + n end
end

-- The crafting a pick still needs at its camp stations: share = the part of its own crafts left to make, Left(material, the
-- units its plan crafts) = those it still crafts. mark: a station its materials need no more is marked done. One planned
-- before FRV-1004 says no seconds: its crafts at the usual cast
function FM.CampLeft(p, share, Left, mark)
    local craft, secs = FM.CampCraftOf(p), {}
    if not craft then return nil end
    local who = FM.CampNeeds(craft)
    for _, s in ipairs(type(p.stations) == "table" and p.stations or EMPTY) do
        local own = tonumber(s.secs)
            or not s.mat and not s.crafts and (tonumber(p.runs) or 0) * FM.CampCast(p.row and p.row.craft or EMPTY) or 0
        local left = 0
        for key, n in pairs(type(s.crafts) == "table" and s.crafts or EMPTY) do
            local m = type(p.mats) == "table" and type(p.mats[key]) == "table" and p.mats[key] or EMPTY
            local planned = tonumber(m.craft) or 0
            if planned > 0 then left = left + n * math_max(0, math_min(1, Left(key, planned) / planned)) end
        end
        if mark and s.mat then s.done = left <= 0 or nil end
        left = left + share * own
        if left > 0 and FM.IsCampStation and FM.IsCampStation(s) then secs[who .. "@" .. s.name] = left end
    end
    return next(secs) and secs or nil
end

-- The part of a pick's own crafts left to make by its progress now, and whether some are made since its plan
local function ShareLeft(p)
    local crafted, made = FM.PickProgress(p), tonumber(p.made) or 0
    local since = crafted and crafted - (tonumber(p.base) or 0) or 0
    return made > 0 and math_max(0, math_min(1, 1 - since / made)) or 1, since > 0
end

-- The same of a pick of the plan shown, by its progress now
function FM.CampShown(p)
    return FM.CampLeft(p, (ShareLeft(p)), function(key, planned) return FM.CraftsLeft and FM.CraftsLeft(p, key) or planned end)
end

-- What judging a craft reads of the plan's camp stations, in one text (FRV-770's kept looks)
function FM.CampState(row)
    local list = {}
    local function Add(craft)
        local s = FM.CampStationOf(craft)
        if not s then return end
        local who = FM.CampNeeds(craft)
        local id, left = who .. "@" .. s.name, FM.CampCooldown(who)
        list[#list + 1] = table_concat({ id, tostring(PP.P.camp.at[who]), left and math_ceil(left / 60) or 0, PP.P.camp.secs[id] or 0,
            PP.P.camp.ahead[id] or 0, FM.StationSeconds and FM.StationSeconds(s, craft.other) or 0 }, ":")
    end
    if row.craft then
        Add(row.craft)
        for _, part in ipairs(row.parts or EMPTY) do Add(FM.CampPart(part)) end
    end
    return table_concat(list, " ")
end

-- Why a pick of a plan that is held stands no more (FRV-1003): it crafted a material at a camp station its character cannot
-- place now, and the units still missing would have to be bought. nil when it stands
function FM.CampLost(pick, was)
    for key, m in pairs(type(was) == "table" and type(was.mats) == "table" and was.mats or EMPTY) do
        local now = pick.mats and pick.mats[key]
        if type(m) == "table" and (tonumber(m.craft) or 0) > 0 and now and now.buyWhy and now.buyWhy.gone then
            return Name(key) .. " " .. now.buyWhy.station
        end
    end
    return nil
end

-- Whether a pick or a candidate crafts: what needs a station
function FM.CampCrafts(kind) return kind == "craft" or kind == "wait" or kind == "learn" end

-- The craft of a pick, being made (cand), shown (row) or frozen without a row now (its stations as saved), with the
-- stations of the materials it crafts (FRV-1003)
function FM.CampCraftOf(p)
    if not FM.CampCrafts(p.kind) then return nil end
    local row = p.cand and p.cand.row or p.row
    local craft = row and row.craft
    if not craft then
        if not p.stations then return nil end
        craft = { stations = {}, other = p.char ~= nil, char = p.char }
        for _, s in ipairs(p.stations) do
            if not s.mat then craft.stations[#craft.stations + 1] = s end
        end
    end
    return FM.CampWith and FM.CampWith(craft, p) or craft
end

-- Why a craft can be no pick of the plan's own for the station its character would have to place, nil when it can. The
-- second value: whether another station of the plan is why; the third: what it waits for (as pick.waits), for its text
-- (FM.CampLater), nil for one that needs two
function FM.CampWhy(craft)
    local who, names = FM.CampNeeds(craft)
    if not names[1] then return nil end
    local camp, need = PP.P.camp, FM.StationName(names[1])
    local left, later = FM.CampCooldown(who), { char = who, need = names[1], first = camp.at[who] }
    if left then
        return string_format("needs %s: %s camp features are on cooldown for %d min", need, who == PP.P.me and "your" or who .. "'s",
            math_ceil(left / 60)), false, later
    end
    if names[2] then
        return string_format("needs %s and %s, one character can place one an hour (shared cooldown)", need, FM.StationName(names[2]))
    end
    local at = camp.at[who]
    if not at or at == names[1] then return nil end
    return string_format("needs %s, the plan uses %s (1 hour shared cooldown)", need, FM.StationName(at)), true, later
end

-- The same of a candidate: never of one that only lists units, a recipe to level for or your own pick (a plan that is held
-- has its picks as set ones, FM.PlanPin: those are the plan's)
function FM.CampOut(c)
    if not FM.CampCrafts(c.kind) or c.stockOnly or c.set and not c.set.pin then return nil end
    return FM.CampWhy(c.row.craft)
end

function FM.CampMark(candidates)
    for _, c in ipairs(candidates) do c.campOut, c.campOther, c.campLater = FM.CampOut(c) end
end

-- The stations the candidates' own recipes need (none of the taken): P.camp.wanted
function FM.CampWanted(candidates, taken)
    for i, c in ipairs(candidates) do
        if not taken[i] and FM.CampCrafts(c.kind) and not c.stockOnly and not c.campOut then
            local who, names = FM.CampNeeds(c.row.craft)
            if names[1] then
                PP.P.camp.wanted[who] = PP.P.camp.wanted[who] or {}
                PP.P.camp.wanted[who][names[1]] = true
            end
        end
    end
end

-- Whether the station of the plan keeps a candidate of this character from crafting a material at another one (FRV-1003)
function FM.CampRefused(candidates, who)
    for _, c in ipairs(candidates) do
        if FM.CampCrafts(c.kind) and not c.stockOnly and not c.campOut then
            local char, names = FM.CampNeeds(c.row.craft)
            for _, part in ipairs(char == who and not names[1] and c.row.parts or EMPTY) do
                local made = FM.CampPart(part)
                if made and select(2, FM.CampWhy(made)) then return true end
            end
        end
    end
    return false
end

-- A pick that joins the plan brings the station its character places, when it has none yet. Returns whether it did
function FM.CampJoin(pick)
    local who, names = FM.CampNeeds(FM.CampCraftOf(pick))
    if not names[1] or PP.P.camp.at[who] then return false end
    PP.P.camp.at[who] = names[1]
    return true
end

---------------------------------------------------------------- your own picks: one station, the others wait (FRV-1215)
-- Which station a character's picks go by (Decide), in this order:
--   1. While its cooldown runs and the feature that began it is known: that one. Your picks that need another wait until it is
--      over, also once the first one's are done
--   2. In a new plan the one of your own picks. Do they need different ones: the one placed last for one of them, the one
--      crafted at already, else the group whose Expected of what is left to craft, less the station's cost, is the highest.
--      The group in the plan shown gives way only to one that brings KEEP more, so the choice does not change by the hour
--   3. In a plan that is held (an edit, a light pass) the one its open picks need, whoever chose them; once none is open,
--      that of the best group that waits
-- pick.waits = { char = who places it, need = its station, first = the one the plan goes by (nil: not known) }: plain data, saved
-- with the plan. Such a pick is one of the plan's for its materials, purchases and gold, and none for the number of picks,
-- their Expected and their station. A pick of the plan's own that is kept out says the same (pick.campLater, as waits)
local KEEP, HOUR = 0.1, 3600
FM.CAMP_CLASH = "its picks need different crafting stations" -- why the next plan is another one (FM.PlanWait)
FM.CAMP_LAST = 1000 -- the places of the picks that wait, until the plan has all of its own (FM.CampRanks)

-- An entry of Decide's list joins it when its craft needs a station to place: e = { key, own, shown = in the plan shown, worth =
-- its Expected left, started, since = when its crafts began to count (a new plan moves its planAt, not that), p or c }
local function Enter(list, craft, e)
    if not craft then return end
    local who, names = FM.CampNeeds(craft)
    if not names[1] then return end
    e.who, e.need, e.all = who, names[1], {}
    for _, s in ipairs(craft.stations) do -- (one that stands too)
        if FM.IsCampStation(s) then e.all[tostring(s.key)] = s.name end
    end
    list[#list + 1] = e
end

-- What a pick says for Decide; was: the same one as the plan shown has it (nil: not there)
local function Facts(p, was)
    local share, started = ShareLeft(p)
    return { key = p.key, own = (p.frozen or p.amountSet) and true or false, p = p, worth = (tonumber(p.expected) or 0) * share,
        started = started, since = tonumber(p.since) or tonumber(p.planAt) or 0,
        shown = was ~= nil and not was.extra and not was.waits }
end

-- The last camp feature a character placed, while its hour can still run: its item key and time
local function LastPlaced(who)
    local at, key
    if FM.StationLast then at, key = FM.StationLast(who) end
    if at and FM.Now() - at < HOUR then return key, at end
    return nil
end

-- The stations of the entries, each character's by itself: { [who] = station }, { [who] = the entry that brings it }. Your
-- own that need another one get e.waits. held: a plan that is held
local function Decide(list, held)
    local chars, at, by = {}, {}, {}
    for i, e in ipairs(list) do
        e.i, chars[e.who] = i, chars[e.who] or {}
        table.insert(chars[e.who], e)
    end
    for who, all in pairs(chars) do
        local left
        if PP.P then left = FM.CampCooldown(who) else left = FM.CampCooldownLeft and FM.CampCooldownLeft(who) end
        local placed = left and LastPlaced(who)
        local Stays, first
        if placed then
            for _, e in ipairs(all) do first = first or e.all[placed] end
            first = first or FM.GetName(placed)
            Stays = function(e) return e.all[placed] ~= nil end
        else
            local groups, order, anyShown = {}, {}, false
            local lastAt, lastKey
            if FM.StationLast then lastAt, lastKey = FM.StationLast(who) end
            for _, e in ipairs(all) do
                local g = groups[e.need]
                if not g then
                    g = { name = e.need, i = e.i, worth = 0, shown = false, mine = false, placed = false, started = false }
                    groups[e.need], order[#order + 1] = g, g
                end
                g.worth = g.worth + e.worth
                -- (yes or no, never nil: the rules below compare them, and one the plan shown does not have tells neither)
                g.shown, g.mine, g.started = g.shown or e.shown or false, g.mine or e.own or false, g.started or e.started or false
                g.placed = g.placed or lastAt ~= nil and e.all[lastKey] == e.need and lastAt >= e.since
                anyShown = anyShown or e.shown
            end
            for _, g in ipairs(order) do
                g.kept = g.started and (g.shown or not anyShown)
                if g.shown then g.worth = g.worth + KEEP * math.abs(g.worth) end
            end
            local rules = held and { "shown", "mine", "placed", "started" } or { "placed", "kept" }
            table_sort(order, function(a, b)
                for _, rule in ipairs(rules) do
                    if a[rule] ~= b[rule] then return a[rule] end
                end
                if a.worth ~= b.worth then return a.worth > b.worth end
                return a.i < b.i
            end)
            first = order[1].name
            Stays = function(e) return e.need == first end
        end
        for _, e in ipairs(all) do
            if Stays(e) then
                if not at[who] then at[who], by[who] = e.need, e end
            elseif e.own then
                e.waits = { char = who, need = e.need, first = first }
            end
        end
    end
    return at, by
end

-- The entries of the plan shown; pick: one that is put into it now, in place of the one it has of the item
local function ShownList(picks, pick)
    local list, was = {}, nil
    local function Add(p, old)
        if not p.extra and not p.hiddenNow and not (p.done or FM.PickDone(p)) then Enter(list, FM.CampCraftOf(p), Facts(p, old)) end
    end
    for _, p in ipairs(picks) do
        if pick and p.key == pick.key then was = p else Add(p, p) end
    end
    if pick then Add(pick, was) end
    return list
end

-- What a pick of yours that is put into the plan shown waits for (as pick.waits), nil: it is one of the plan
function FM.CampWaiting(picks, pick)
    local list = ShownList(picks, pick)
    Decide(list, true)
    for _, e in ipairs(list) do
        if e.p == pick then return e.waits end
    end
    return nil
end

-- Your picks of the plan shown that wait and need not any more, or the other way round: { [item] = waits, or false }, and
-- them in one text, nil for none
function FM.CampMoved(picks)
    local moved, text = {}, {}
    local function Add(key, waits)
        moved[key] = waits or false
        text[#text + 1] = key .. (waits and " waits" or " back")
    end
    local list = ShownList(picks)
    Decide(list, true)
    local seen = {}
    for _, e in ipairs(list) do
        seen[e.key] = true
        if e.own and (e.waits ~= nil) ~= (e.p.waits ~= nil) then Add(e.key, e.waits) end
    end
    -- (one that is done, or whose station stands now, needs none to place; one that is yours no more leaves, FM.CampLeave)
    for _, p in ipairs(picks) do
        if p.waits and not p.extra and not p.hiddenNow and not (seen[p.key] and (p.frozen or p.amountSet)) then Add(p.key) end
    end
    return moved, text[1] and table_concat(text, ", ") or nil
end

-- The stations of a plan being made: of your picks, the frozen ones and those with your number (set; a plan that is held:
-- its own too) but those whose number ended in an earlier try (skip), then what the plan chose for the others. Yours that
-- wait leave both lists. P.wait = { frozen = all your frozen picks, those in the plan first, set = the candidates that wait,
-- picks = the picks that wait, a frozen one from the start, one with your number once it is judged }
function FM.CampFix(frozen, set, skip, held)
    local list, camp, shown = {}, PP.P.camp, {}
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do shown[p.key] = p end
    for _, p in ipairs(frozen) do Enter(list, FM.CampCraftOf(p), Facts(p, shown[p.key])) end
    local plan = {}
    for _, c in ipairs(set) do
        local key, pin = c.row.key, c.set.pin
        if FM.CampCrafts(c.kind) and not (skip and skip[key]) and not (pin and FM.CampOut(c)) then
            local was = c.set.was or shown[key]
            -- (one the plan shown does not have: by the profit of its row)
            local e = was and Facts(was, was) or { worth = math_max(0, tonumber(c.row.profit) or 0) * (tonumber(c.left) or 1), since = PP.P.now }
            e.key, e.own, e.c, e.p, e.since = key, not pin, c, nil, tonumber(c.set.since) or e.since
            -- (a plan that is held: with the stations its picks craft their materials at, FRV-1003)
            Enter(pin and plan or list, pin and FM.CampWith and FM.CampWith(c.row.craft, c.set.was) or c.row.craft, e)
        end
    end
    for _, e in ipairs(plan) do list[#list + 1] = e end
    local at, by = Decide(list, held)
    for who, name in pairs(at) do camp.at[who], camp.by[who] = name, by[who].key end
    for who, name in pairs(camp.chosen) do camp.at[who] = camp.at[who] or name end
    local wait, waits = { frozen = {}, set = {}, picks = {} }, {}
    for _, e in ipairs(list) do waits[e.key] = e.waits end
    for i = #frozen, 1, -1 do
        local p = frozen[i]
        if waits[p.key] then
            p.waits = waits[p.key]
            table.insert(wait.picks, 1, table.remove(frozen, i))
        end
    end
    for i = #set, 1, -1 do
        if waits[set[i].row.key] then
            set[i].waits = waits[set[i].row.key]
            table.insert(wait.set, 1, table.remove(set, i))
        end
    end
    for _, p in ipairs(frozen) do wait.frozen[#wait.frozen + 1] = p end
    for i, p in ipairs(wait.picks) do
        p.frozenPos, wait.frozen[#wait.frozen + 1] = FM.CAMP_LAST + i, p
    end
    PP.P.wait = wait
end

-- Whether a pick can still make units for another one (FM.PickLinks): one that waits for its station makes them after the
-- plan's picks are done, so only for one that waits for the same station; the others buy theirs
function FM.CampMakes(giver, taker)
    return not giver.waits or taker.waits ~= nil and taker.waits.need == giver.waits.need
end

-- What a pick with your number waits for, just judged: one of these, or one that crafts a material nobody sells at another
-- station than the plan's (FM.CampMats, forced), which only that shows. nil: it takes its place in the plan
function FM.CampJudged(c, pick)
    if c.set.pin or c.waits then return c.waits end
    local list = {}
    if not select(2, FM.CampNeeds(c.row.craft or EMPTY))[1] then Enter(list, FM.CampCraftOf(pick), {}) end
    local e = list[1]
    if not e then return nil end
    local first = PP.P.camp.at[e.who]
    local placed = FM.CampCooldown(e.who) and LastPlaced(e.who)
    if placed then
        if e.all[placed] then return nil end
        first = FM.GetName(placed)
    end
    return first and first ~= e.need and { char = e.who, need = e.need, first = first } or nil
end

-- Such a pick takes what it needs of the pass (Commit), and no place of the plan
function FM.CampLate(pick, waits, Commit)
    local list = PP.P.wait.picks
    pick.waits, list[#list + 1] = waits, pick
    Commit(pick, FM.CAMP_LAST + #list)
end

-- Your numbers that wait, before any pick of the plan's own takes gold or units (trial: only what they need, the caller
-- undoes it). Judge and Failed: the pass's for a pick with your number. Returns their gold, and the same with the deposits
function FM.CampLateSets(trial, Judge, Failed, Commit)
    local P, gold, all = PP.P, 0, 0
    local share, rateShare, ahead, tried = P.perPick, P.rateShare, P.goldAhead, P.tried
    for _, c in ipairs(P.wait.set) do
        local pick, reason = Judge(c)
        if pick then
            gold = gold + math_max(0, pick.invest or 0)
            all = all + math_max(0, (pick.invest or 0) + (pick.deposit or 0))
            if trial then Commit(pick, FM.CAMP_LAST) else FM.CampLate(pick, c.waits, Commit) end
        elseif not trial then
            Failed(c, reason)
        end
    end
    P.perPick, P.rateShare, P.goldAhead, P.tried = share, rateShare, ahead, tried
    return gold, all
end

-- The numbers of the picks that wait are known once the plan has all of its own (n): what they take of your units is named with
-- them. picks: the plan's, whose materials say who takes how many (nil: the pass's own notes). A frozen pick's are as saved
function FM.CampRanks(n, picks)
    local function Set(list)
        for _, t in ipairs(type(list) == "table" and list or EMPTY) do
            if t.rank > FM.CAMP_LAST then t.wait = t.rank - FM.CAMP_LAST end
            if t.wait then t.rank = n + t.wait end
        end
    end
    if not picks then
        for _, list in pairs(PP.P.taken) do Set(list) end
        for i, p in ipairs(PP.P.wait.picks) do p.rank, p.frozenTaken = n + i, nil end
    end
    for _, p in ipairs(picks or EMPTY) do
        for _, m in pairs(not p.frozen and type(p.mats) == "table" and p.mats or EMPTY) do Set(type(m) == "table" and m.taken) end
    end
end

-- In the list of a plan those that wait come after the plan's picks, before those out of scope
function FM.CampLast(picks)
    local plan, wait, rest = {}, {}, {}
    for _, p in ipairs(picks) do
        local list = p.extra and rest or p.waits and wait or plan
        list[#list + 1] = p
    end
    if not wait[1] then return end
    local i = 0
    for _, list in ipairs({ plan, wait, rest }) do
        for _, p in ipairs(list) do
            i = i + 1
            picks[i] = p
        end
    end
end

-- A pick that waits and is yours no more (unfrozen): it is out of scope as any other, its gold is free
function FM.CampLeave(trade)
    local left = false
    for _, p in ipairs(trade.picks) do
        if p.waits and not (p.frozen or p.amountSet) then
            p.extra, p.campLater, p.waits, left = true, p.waits, nil, true
            for i = #(p.reasons or EMPTY), 1, -1 do
                if p.reasons[i].camp then table.remove(p.reasons, i) end
            end
            p.outNotes = FM.CampOutNote(p)
        end
    end
    if left then FM.NumberPicks(trade) end
    return left
end

---------------------------------------------------------------- "Later: needs a Tanning Rack, from 23:31 (in 57 min)."

local function Clock(t) return date("%H:%M", t) end

-- The picks of a plan that still need a station of a character, by their numbers: "picks #4 and #5", nil for none, and
-- whether it was placed since one of them was planned
local function OpenAt(picks, who, name)
    local nums, placed = {}, false
    local at, key
    if FM.StationLast then at, key = FM.StationLast(who) end
    for _, p in ipairs(picks) do
        if not p.extra and not p.waits and not p.hiddenNow and p.rank and not (p.done or FM.PickDone(p)) then
            local craft = FM.CampCraftOf(p)
            local s = craft and FM.CampNeeds(craft) == who and FM.CampStationOf(craft, name)
            if s then
                nums[#nums + 1] = "#" .. p.rank
                placed = placed or at ~= nil and tostring(s.key) == key and at >= (tonumber(p.since) or tonumber(p.planAt) or math.huge)
            end
        end
    end
    if not nums[1] then return nil, placed end
    return (nums[2] and "picks " or "pick ") .. table_concat(nums, ", ", 1, math_max(1, #nums - 1)) .. (nums[2] and " and " .. nums[#nums] or ""), placed
end

-- Why a pick is not in the plan now although it is good (waits, or a pick of the plan's own that is kept out: campLater), and
-- from when it can be crafted, as of this moment: "Later: needs a Tanning Rack, from 23:31 (in 57 min). You placed the Sewing
-- Machine at 22:31." Returns it, the line under it in the tooltip, and for the chat what is left to do; nil for any other pick.
-- picks: the plan it is of (nil: the one shown). "about": the client does not tell the cooldown, it is counted from the placing
function FM.CampLater(pick, picks)
    local w = type(pick) == "table" and (pick.waits or pick.campLater)
    if type(w) ~= "table" or pick.done or FM.PickDone(pick) then return nil end
    picks = picks or type(FM.trade) == "table" and FM.trade.picks or EMPTY
    local who, need = w.char, FM.StationName(w.need)
    local me = who == FM.PlayerName()
    local use = string_format("Or use %s someone else placed.", need)
    local left, counted
    if FM.CampCooldownLeft then left, counted = FM.CampCooldownLeft(who) end
    if left then
        local text = string_format("from %s%s (in %d min)", counted and "about " or "", Clock(FM.Now() + left), math_ceil(left / 60))
        local key, at = LastPlaced(who)
        local name = key and FM.GetName(key)
        for _, p in ipairs(key and picks or EMPTY) do
            for _, s in ipairs(not name and type(p.stations) == "table" and p.stations or EMPTY) do
                if tostring(s.key) == key then name = s.name end
            end
        end
        return string_format("Later: needs %s, %s.%s", need, text, name and string_format(" %s placed the %s at %s.", me and "You" or who, name, Clock(at)) or ""),
            use, "it can be placed " .. text
    end
    local first = FM.CampTaken(picks)[who] or w.first
    local open, placed
    if first and first ~= w.need then open, placed = OpenAt(picks, who, first) end
    if not open then
        return string_format("Later: needs %s%s.", need, pick.waits and "" or ", the next new plan can take it"), use, "it can be placed now"
    end
    if placed then
        return string_format("Later: finish %s first, or place the %s now.", open, w.need), use,
            string_format("finish %s first, or place it now", open)
    end
    return string_format("Later: needs %s, at the earliest 1 hour after %s the %s (%s).", need, me and "you place" or who .. " places", first, open),
        use, string_format("place it at the earliest 1 hour after the %s", first)
end

-- The chat line of a pick you accepted or froze out of scope that waits: "Barbaric Bracers waits for its Tanning Rack: place it at
-- the earliest 1 hour after the Sewing Machine." nil for one that joined the plan
function FM.CampAccepted(pick)
    local _, _, text = FM.CampLater(pick)
    if not text then return nil end
    return string_format("%s waits for its %s: %s.", Name(pick.key), (pick.waits or pick.campLater).need, text)
end

-- The note of a pick out of scope (text: the plan's own), first in its reasons; one its station keeps out says from when it can
-- be crafted instead, in two lines (FM.CampLater). Returns how many lines it has (pick.outNotes)
function FM.CampOutNote(p, text)
    p.reasons = type(p.reasons) == "table" and p.reasons or {}
    if not p.campLater then
        table.insert(p.reasons, 1, { "n", text, ORANGE })
        return 1
    end
    for n = 2, 1, -1 do table.insert(p.reasons, 1, { "n", "", ORANGE, later = n }) end
    return 2
end

-- The notes of a pick out of scope with your number: that the plan stays as it is, and before it what its station says
function FM.PickAmountOut(p)
    p.reasons = type(p.reasons) == "table" and p.reasons or {}
    table.insert(p.reasons, 1, { "n", FM.PICK_AMOUNT_OUT, PP.GREY })
    p.outNotes = 1 + (p.campLater and FM.CampOutNote(p) or 0)
end

-- The reasons of a pick with those lines as of now (the tooltip draws them, ui/table/Tooltips.lua)
function FM.CampReasons(pick, picks)
    local reasons = type(pick.reasons) == "table" and pick.reasons or {}
    if pick.waits or pick.campLater then
        local text, use = FM.CampLater(pick, picks)
        for _, r in ipairs(reasons) do
            if r.later and text then r[2] = r.later == 1 and text or use end
        end
    end
    return reasons
end

-- The two lines on the picks of a plan that wait (marked camp: FM.AddCampNotes takes the earlier ones off first), and on those
-- kept out the text of now (FM.CampRemark)
function FM.CampLaterNotes(picks)
    for _, p in ipairs(picks) do
        if p.waits and not p.extra then
            p.reasons = type(p.reasons) == "table" and p.reasons or {}
            for n = 2, 1, -1 do table.insert(p.reasons, 1, { "n", "", ORANGE, camp = true, later = n }) end
        end
        FM.CampReasons(p, picks)
    end
    FM.CampTimer(picks)
end

---------------------------------------------------------------- the minutes run, and a pick that waited is back
do
    local nextLook, tried, pending

    -- The next look at the picks that wait, where a cooldown runs: when it is over, and each full minute while a table shows
    -- the minutes or your own cooldown is only counted (the client may tell a shorter one)
    function FM.CampTimer(picks)
        if not (C_Timer and C_Timer.After and FM.CampCooldownLeft) then return end
        local open, wait = FM.TableAnyShown and FM.TableAnyShown() and true or false, nil
        for _, p in ipairs(picks) do
            local w = p.waits or open and p.campLater
            if w then
                local left, counted = FM.CampCooldownLeft(w.char)
                if left and (open or counted and w.char == FM.PlayerName()) then left = left % 60 > 0 and left % 60 or 60 end
                if left and (not wait or left < wait) then wait = left end
            end
        end
        if not wait then return end
        local now = FM.Now()
        local at = now + math_ceil(wait)
        if nextLook and nextLook > now and nextLook <= at then return end
        nextLook = at
        C_Timer.After(at - now + 1, function()
            if nextLook ~= at then return end -- an earlier one came since
            nextLook = nil
            if FM.Now() >= at then FM.CampLook() end -- (a client's timer is never early, HideTimer's second of room)
        end)
    end

    -- The plan shown follows its stations: a pick of yours whose station can be placed now is back, one that needs another than
    -- the one you placed waits (trade/calc/Light.lua SyncHeld); else the table shows the minutes of now. One that cannot be put
    -- right (its number gives no pick now, there is no scan) is tried once, the next plan has it: else each draw would ask for
    -- the next. While a pass runs nothing moves and nothing is drawn for it, its end looks again (FM.DataAfterPass)
    function FM.CampLook()
        local trade = FM.trade
        if FM.TradeBusy and FM.TradeBusy() then return end
        if type(trade) ~= "table" or type(trade.picks) ~= "table" or FM.MarketEnabled and not FM.MarketEnabled() then return end
        local _, text = FM.CampMoved(trade.picks)
        if text and text ~= tried and FM.ReplanPicks and FM.ReplanPicks() then
            tried = select(2, FM.CampMoved(trade.picks))
        else
            tried = text
            if FM.PlanWait and select(2, FM.CampTaken(trade.picks)) then FM.PlanWait(FM.CAMP_CLASH) end
            if FM.RefreshTable and FM.TableAnyShown and FM.TableAnyShown() then FM.RefreshTable() end
        end
        FM.CampTimer(trade.picks)
    end

    -- Before the table draws the plan (ui/table/Render.lua): what you crafted, completed or took out since may let one in
    function FM.CampFollow()
        local picks = type(FM.trade) == "table" and FM.trade.picks
        if type(picks) ~= "table" then return end
        FM.CampTimer(picks)
        local _, text = FM.CampMoved(picks)
        if not text then tried = nil end
        if pending or not text or text == tried or FM.TradeBusy and FM.TradeBusy() or not (C_Timer and C_Timer.After) then return end
        pending = true
        C_Timer.After(0, function()
            pending = false
            FM.CampLook()
        end)
    end
end

-- The characters whose station is still open and whose candidates (none of the taken) need different ones: { { who, names =
-- the stations in the candidates' order, of = { [name] = their indexes }, mats = the same of those that need it for a
-- material only (FRV-1003), craft = { [name] = a recipe that needs it } } }. tried: { [who] = { [name] = true } }, those that
-- gave no pick in an earlier try of this plan: what is left is the choice, also a single one
function FM.CampContest(candidates, taken, tried)
    local list, by = {}, {}
    local function Add(who, name, i, craft, field)
        if PP.P.camp.at[who] or tried and tried[who] and tried[who][name] then return end
        if not by[who] then
            by[who] = { who = who, names = {}, of = {}, mats = {}, craft = {} }
            list[#list + 1] = by[who]
        end
        local w = by[who]
        if not w.craft[name] then
            w.craft[name], w.of[name], w.mats[name] = craft, {}, {}
            w.names[#w.names + 1] = name
        end
        local at = w[field][name]
        if at[#at] ~= i then at[#at + 1] = i end
    end
    for i, c in ipairs(candidates) do
        if not taken[i] and FM.CampCrafts(c.kind) and not c.stockOnly and not c.campOut then
            local who, names = FM.CampNeeds(c.row.craft)
            if names[1] then
                Add(who, names[1], i, c.row.craft, "of")
            else
                for _, part in ipairs(c.row.parts or EMPTY) do
                    local made = FM.CampPart(part)
                    local need = made and not FM.CampWhy(made) and select(2, FM.CampNeeds(made)) or EMPTY
                    if need[1] then Add(who, need[1], i, made, "mats") end
                end
            end
        end
    end
    local out = {}
    for _, w in ipairs(list) do
        if w.names[2] or tried and tried[w.who] then out[#out + 1] = w end
    end
    return out
end

-- What a station costs the plan once: nothing when the craft's character holds one, else the cheapest way to get one
-- (FM.PicksStationPrice, its Blueprint's charge, FRV-454)
function FM.CampCharge(craft, name)
    for _, s in ipairs(FM.CraftStations(craft, nil, not PP.P.ownStock)) do
        if s.name == name then
            if s.own > 0 or s.placed then return 0 end
            local price, bp = FM.PicksStationPrice(s, craft), FM.PicksBlueprintOf(s, craft)
            return bp and math_min(price or math.huge, bp.cost) or price or 0
        end
    end
    return 0
end

-- The units held of a candidate that is kept out, as one that only lists them; nil when none are held
function FM.CampStock(c)
    local s = c.orStock or c.campStock
    if not s and c.holder then
        s = { kind = "craft", row = c.row, stockOnly = true, stockOf = c.holder }
        c.campStock = s
    end
    if s then s.of, s.stockWhy, s.hours = c, c.campOut, c.hours end
    return s
end

-- The stations of the picks of the plan shown (not key's; without those that wait): { [character] = the one of your own picks,
-- else of the plan's, the first by its place }, and whether the next plan has another: a pick of the plan's own needs another one
-- than yours, or one of yours waits only for picks of the plan's own (rule 2 of Decide)
function FM.CampTaken(picks, key)
    local at, mine, clash = {}, {}, false
    for _, yours in ipairs({ true, false }) do
        for _, p in ipairs(picks) do
            local own = (p.frozen or p.amountSet) and true or false
            if own == yours and not p.extra and not p.waits and not p.done and not p.hiddenNow and p.key ~= key then
                local who, names = FM.CampNeeds(FM.CampCraftOf(p))
                for _, name in ipairs(names) do
                    at[who], mine[who] = at[who] or name, mine[who] or yours
                    if at[who] ~= name and not yours then clash = true end
                end
            end
        end
    end
    for _, p in ipairs(picks) do
        local w = p.waits
        if w and p.key ~= key and at[w.char] and not mine[w.char] and not FM.CampCooldownLeft(w.char) then clash = true end
    end
    return at, clash
end

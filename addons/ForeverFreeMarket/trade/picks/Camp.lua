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

---------------------------------------------------------------- one camp station a character (FRV-952)
-- Every camp feature shares one cooldown of an hour (FM.CampCooldownLeft) and stands 15 minutes once placed, so what one
-- character crafts in one go can need at most one crafting station it has to place. The plan's own picks keep to that:
--   * each character that crafts places one station for the plan (P.camp.at): the one of your own picks there (accepted,
--     frozen, added or with your number, the first by its place), else the one whose picks together bring the most
--     (ChooseStations in FM.PlanPass), else the one the first pick that needs one brings with it
--   * a candidate that needs another one (campOut: why, FM.CampWhy) is no pick of the plan: "Also good, but out of scope"
--     says so, and only units of it you hold can be one, a Stock pick (FM.CampStock)
--   * while the character's cooldown runs none that needs a station it has not placed is one
--   * your own picks are never kept out; two of them that need different stations keep FRV-523's note (FM.AddCampNotes)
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
                if mine and other then why, other = nil, nil end -- (your own pick: it goes to that station anyway)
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
    local trial, of = plan.trial, {}
    for key in pairs(camp.no) do
        if (trial.crafted[key] or 0) > 0 then
            PP.P.campForced = PP.P.campForced or {}
            PP.P.campForced[key] = true
        end
    end
    for key, m in pairs(camp.of) do
        local n = trial.crafted[key] or 0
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

-- The same of a pick of the plan shown, by its progress now
function FM.CampShown(p)
    local crafted, made = FM.PickProgress(p), tonumber(p.made) or 0
    local share = crafted and made > 0 and math_max(0, math_min(1, 1 - (crafted - (tonumber(p.base) or 0)) / made)) or 1
    return FM.CampLeft(p, share, function(key, planned) return FM.CraftsLeft and FM.CraftsLeft(p, key) or planned end)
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
-- second value: whether another station of the plan is why
function FM.CampWhy(craft)
    local who, names = FM.CampNeeds(craft)
    if not names[1] then return nil end
    local camp, need = PP.P.camp, FM.StationName(names[1])
    local left = FM.CampCooldown(who)
    if left then
        return string_format("needs %s: %s camp features are on cooldown for %d min", need, who == PP.P.me and "your" or who .. "'s",
            math_ceil(left / 60))
    end
    if names[2] then
        return string_format("needs %s and %s, one character can place one an hour (shared cooldown)", need, FM.StationName(names[2]))
    end
    local at = camp.at[who]
    if not at or at == names[1] then return nil end
    return string_format("needs %s, the plan uses %s (1 hour shared cooldown)", need, FM.StationName(at)), true
end

-- The same of a candidate: never of one that only lists units, a recipe to level for or your own pick (a plan that is held
-- has its picks as set ones, FM.PlanPin: those are the plan's)
function FM.CampOut(c)
    if not FM.CampCrafts(c.kind) or c.stockOnly or c.set and not c.set.pin then return nil end
    return FM.CampWhy(c.row.craft)
end

function FM.CampMark(candidates)
    for _, c in ipairs(candidates) do c.campOut, c.campOther = FM.CampOut(c) end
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

-- The stations your own picks bring: the frozen ones and those with your number by their places (a plan that is held: then
-- its own by theirs), but those whose number ended in an earlier try (skip); then what the plan chose for the others
function FM.CampFix(frozen, set, skip)
    local list, camp = {}, PP.P.camp
    for _, p in ipairs(frozen) do list[#list + 1] = { pos = p.frozenPos or 1, key = p.key, craft = FM.CampCraftOf(p) } end
    for _, c in ipairs(set) do
        if FM.CampCrafts(c.kind) and not (skip and skip[c.row.key]) and not (c.set.pin and FM.CampOut(c)) then
            -- (a plan that is held: with the stations its picks craft their materials at, FRV-1003)
            local craft = c.set.pin and FM.CampWith and FM.CampWith(c.row.craft, c.set.was) or c.row.craft
            list[#list + 1] = { pos = c.set.pos or 1, key = c.row.key, craft = craft, pin = c.set.pin }
        end
    end
    for i, e in ipairs(list) do e.i = i end
    table_sort(list, function(a, b)
        if (a.pin or false) ~= (b.pin or false) then return not a.pin end
        if a.pos ~= b.pos then return a.pos < b.pos end
        return a.i < b.i
    end)
    for _, e in ipairs(list) do
        local who, names = FM.CampNeeds(e.craft)
        if names[1] and not camp.at[who] then camp.at[who], camp.by[who] = names[1], e.key end
    end
    for who, name in pairs(camp.chosen) do camp.at[who] = camp.at[who] or name end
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

-- The stations of the picks of the plan shown (not key's): { [character] = the one of your own picks, else of the
-- plan's, the first by its place }, and whether a pick of the plan's own needs another one than that
function FM.CampTaken(picks, key)
    local at, clash = {}, false
    for _, yours in ipairs({ true, false }) do
        for _, p in ipairs(picks) do
            local own = (p.frozen or p.amountSet) and true or false
            if own == yours and not p.extra and not p.done and not p.hiddenNow and p.key ~= key then
                local who, names = FM.CampNeeds(FM.CampCraftOf(p))
                for _, name in ipairs(names) do
                    at[who] = at[who] or name
                    if at[who] ~= name and not yours then clash = true end
                end
            end
        end
    end
    return at, clash
end

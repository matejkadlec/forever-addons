local _, FM = ...

-- The ranks of a profession (FRV-1307, FRV-1322): each raises the most skill it can have, and asks for a skill and a
-- character level itself. Level up's route (trade/Leveling.lua) names the ranks still to train on its way and ends where
-- the character's level ends the training.
-- Seen in game: the trainers ForeverArtisan's Trade Contacts saved for the maintainer (all three ranks of Tailoring,
-- Leatherworking and Engineering, the first two of Alchemy and Enchanting, the first of Blacksmithing; Mining's without a
-- level; the books at their vendors), the others as ForeverArtisan's own tables state them. What is not known is left out

local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local string_find = string.find
local string_format = string.format
local string_match = string.match
local table_insert = table.insert

local EMPTY = {}

-- cap = the skill the rank before ends at, max = its own; skill and level = what it asks for (level 0: none, nil: not
-- known); cost = a trainer's usual price in copper (at Friendly 10% less), nil: not known
FM.PROFESSION_RANKS = {
    { name = "Journeyman", cap = 75, max = 150, skill = 50, level = 10, cost = 500 },
    { name = "Expert", cap = 150, max = 225, skill = 125, level = 20, cost = 5000 },
    { name = "Artisan", cap = 225, max = 300, skill = 200, level = 35, cost = 50000 },
}

-- What differs, by profession and rank. book = the item that teaches it, quest = no trainer does, at = who has it, by
-- faction (both the same where one serves both)
local DIRGE = "Dirge Quikcleave, Gadgetzan, Tanaris"
local NO_LEVEL = { level = 0 }
local OWN = {
    Mining = { Journeyman = NO_LEVEL, Expert = NO_LEVEL, Artisan = NO_LEVEL },
    Cooking = {
        Journeyman = NO_LEVEL,
        Expert = { book = "16072", level = false, cost = 10000, title = "Expert Cookbook",
            at = { Horde = "Wulan, Shadowprey Village, Desolace", Alliance = "Shandrina, Mystral Lake, Ashenvale" } },
        Artisan = { quest = true, skill = 225, cost = false, at = { Horde = DIRGE, Alliance = DIRGE } },
    },
    ["First Aid"] = {
        Journeyman = NO_LEVEL,
        Expert = { book = "16084", level = false, cost = 10000, title = "Expert First Aid - Under Wraps",
            at = { Horde = "Balai Lok'Wein, Brackenwall Village, Dustwallow Marsh",
                Alliance = "Deneb Walker, Stromgarde Keep, Arathi Highlands" } },
        Artisan = { quest = true, skill = 225, cost = false, at = { Horde = "Doctor Gregory Victor, Hammerfall, Arathi Highlands",
            Alliance = "Doctor Gustaf VanHowzen, Theramore Isle, Dustwallow Marsh" } },
    },
}

-- A value of a profession's rank: its own where it has one (false: not known), else every profession's
local function Value(prof, rank, field)
    local own = OWN[prof] and OWN[prof][rank.name]
    local v = own and own[field]
    if v == nil then v = rank[field] end
    return v or nil
end

-- What a recipe over the cap of a character's rank needs first (FRV-1335): the title of the last rank on the way ("Artisan
-- Tailoring") and the highest character level those ranks ask for (0: none, or not known); nil within the cap (req: the
-- recipe's skill) and while the cap is not known
function FM.RankFor(prof, cap, req)
    if not (prof and type(cap) == "number" and cap > 0 and type(req) == "number" and req > cap) then return nil end
    local title, level
    for _, rank in ipairs(FM.PROFESSION_RANKS) do
        if rank.max > cap and rank.cap < req then
            local needs = Value(prof, rank, "level") or 0
            title, level = rank.name .. " " .. prof, level and level > needs and level or needs
        end
    end
    return title, level
end

-- The row tooltip's line of a recipe still to learn over the cap of its character's rank: "Needs Artisan Tailoring (your
-- rank ends at 225)", with the rank's level while the character lacks it; nil for any other
function FM.RankLine(craft)
    if type(craft) ~= "table" or craft.learned ~= false then return nil end
    local need = select(6, FM.SkillUpLevel(craft))
    local title, level = FM.RankFor(craft.profName, craft.skillCap, need)
    if not title then return nil end
    local have = FM.CraftLevel(craft)
    local who = FM.CraftOtherChar(craft)
    return string_format("Needs %s%s (%s rank ends at %d)", title, have and level > have and string_format(" and level %d", level) or "",
        who and who .. "'s" or "your", craft.skillCap)
end

-- The level of the character a profession's entry (FM.sources.profs) is of: yours now, another one's as last saved; nil
-- while it is not known
function FM.ProfessionCharLevel(p)
    if type(p) ~= "table" then return nil end
    if p.current then return FM.PlayerLevel() end
    local r = FM.R and FM.R()
    local info = r and type(r.charInfo) == "table" and r.charInfo[p.char]
    return type(info) == "table" and tonumber(info.level) or nil
end

-- The trainers you opened that teach a profession's ranks (ForeverArtisan's Trade Contacts; none of the other faction):
-- { [rank's name] = { { npc, where, cost, skill, level, and its place as FM.NearestOf reads it }, ... } }. A rank's line
-- is "Journeyman Tailoring" or "Expert Alchemist" with the profession's skill as its requirement; also one the visitor
-- knew already. In another language than English its name is not known: no trainer is named
local function Trainers(prof)
    local db = _G.ForeverArtisanContactsDB
    local out = {}
    for _, entry in pairs(type(db) == "table" and type(db.entries) == "table" and db.entries or EMPTY) do
        if type(entry) == "table" and entry.kind == "trainer" and type(entry.skills) == "table" then
            local theirs -- asked once per trainer, and only when it teaches a rank
            for _, line in pairs(entry.skills) do
                local name, req = type(line) == "table" and line.name, type(line) == "table" and line.skillReq
                local of, skill
                if type(name) == "string" and type(req) == "string" then of, skill = string_match(req, "^(.-)%s+(%d+)$") end
                if of and (of == prof or FM.ProfessionOf and FM.ProfessionOf(of) == prof) then
                    for _, rank in ipairs(FM.PROFESSION_RANKS) do
                        if string_find(name, "^" .. rank.name .. " ") then
                            if theirs == nil then theirs = FM.OtherSides and FM.OtherSides(entry) or false end
                            local cost = tonumber(line.priceCopper)
                            if cost == 0 then cost = nil end -- none saved
                            if not theirs then
                                local npc = tostring(entry.name or entry.n or "?")
                                local place = FM.TradeSources and FM.TradeSources.Place
                                out[rank.name] = out[rank.name] or {}
                                table_insert(out[rank.name], { npc = npc, where = place and place(entry) or npc, cost = cost,
                                    skill = tonumber(skill), level = tonumber(line.levelReq), id = tonumber(entry.npcId),
                                    mapID = tonumber(entry.mapID), x = tonumber(entry.x), y = tonumber(entry.y),
                                    zone = entry.zone or entry.mapName, sub = entry.subzone ~= "" and entry.subzone or nil,
                                    reaction = tonumber(entry.reaction),
                                    by = type(entry.seenBy) == "string" and string_match(entry.seenBy, "^([^%-]+)") or nil })
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

-- Who has a book or a quest: the vendor nearest to the character that sells it at its price there, else the one known for
-- your faction
local function Elsewhere(prof, rank, char)
    local at, cost = Value(prof, rank, "at"), Value(prof, rank, "cost")
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local place = not FM.IsSecret(faction) and at[faction or ""] or nil
    local book = Value(prof, rank, "book")
    local vendor = book and FM.VendorFor and FM.VendorFor(book, nil, char)
    if vendor and vendor.npc then
        place = vendor.label and vendor.npc .. ", " .. vendor.label or vendor.npc
        cost = vendor.offer and vendor.offer.unit or cost
    end
    return place, cost
end

-- The nearest of some trainers as Trainers has them, nil without one; second: FM.NearestOf's list
local function Nearest(trainers, char)
    local near = FM.NearestOf and FM.NearestOf(trainers, char)
    local first = near and near.list[1]
    return first and first.offer, near
end

-- Where a rank of FM.ProfessionRanksAhead is trained from where its character is now, and its price there: the names follow
-- the zone, the route keeps what it counted (FRV-1321). Third, for a trainer's: why that one (FM.NearText), fourth: a nearer
-- one you have not opened yet that could teach it
function FM.RankNow(e)
    if e.kind ~= "trainer" then
        for _, rank in ipairs(FM.PROFESSION_RANKS) do
            if rank.name == e.name then return Elsewhere(e.prof, rank, e.char) end
        end
        return e.place, e.cost
    end
    local seen, near = Nearest(e.trainers, e.char)
    local maybe = FM.TrainerMaybe and FM.TrainerMaybe(e.prof, e.skill, e.char, seen and near.list[1])
    if not seen then return nil, e.cost, nil, maybe end
    return seen.where, seen.cost or e.cost, FM.NearText(near, e.char ~= FM.PlayerName() and tostring(e.char) or nil, near.list[1]), maybe
end

-- The ranks a character still trains on the way to a target skill (p: an entry of FM.sources.profs), in their order, and
-- the skill the route can reach: { name, title = "Expert Tailoring", at = the skill it is needed at, skill, level (nil:
-- none or not known), kind = "trainer", "book" or "quest", book = the book's name, place (nil: no trainer opened; of
-- several the nearest, FM.NearestOf, FRV-1321), cost (nil: not known), trainers, prof, char = what FM.RankNow names the one
-- of now by, usual = that cost is the usual one, low = its level is over the character's, stop = the route ends
-- there for that }. level: the character's, nil: not known, nothing is too high; limit: a rank over it ends the route. A
-- profession whose cap is not known has none
function FM.ProfessionRanksAhead(p, target, level, limit)
    local out = {}
    local max = type(p) == "table" and tonumber(p.max) or 0
    if max <= 0 then return out, target end
    local trainers
    for _, rank in ipairs(FM.PROFESSION_RANKS) do
        if rank.max > max and rank.cap < target then
            local e = { name = rank.name, title = rank.name .. " " .. p.name, at = rank.cap,
                skill = Value(p.name, rank, "skill"), level = Value(p.name, rank, "level") }
            if Value(p.name, rank, "book") or Value(p.name, rank, "quest") then
                e.kind = Value(p.name, rank, "quest") and "quest" or "book"
                e.book = Value(p.name, rank, "title")
                e.place, e.cost = Elsewhere(p.name, rank, p.char)
            else
                trainers = trainers or Trainers(p.name)
                e.trainers = trainers[rank.name] or EMPTY
                local seen = Nearest(e.trainers, p.char) or EMPTY
                e.kind, e.place = "trainer", seen.where
                e.skill, e.level, e.cost = seen.skill or e.skill, seen.level or e.level, seen.cost or Value(p.name, rank, "cost")
                e.usual = seen.cost == nil or nil -- the usual price, no trainer's own
            end
            e.prof, e.char = p.name, p.char
            if e.level == 0 then e.level = nil end
            e.low = e.level and level and e.level > level or nil
            out[#out + 1] = e
            if e.low and limit then
                e.stop = true
                return out, rank.cap
            end
        end
    end
    return out, target
end

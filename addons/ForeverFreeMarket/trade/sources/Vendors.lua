local _, FM = ...

-- What vendors and trainers sell and teach for you: their prices at your reputation and Bartering rank, and the ways to
-- learn a recipe from ForeverArtisan's Trade Contacts (ReadContacts)
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local string_find = string.find
local string_match = string.match

local ProfessionOf, SkillInText, Known, IsPattern = TS.ProfessionOf, TS.SkillInText, TS.Known, TS.IsPattern
local List, PatternSpell, RecipeOfPattern, SameRecipe = TS.List, TS.PatternSpell, TS.RecipeOfPattern, TS.SameRecipe
local Joined, Place, ItemLevelReq, RecipeOwnLevel = TS.Joined, TS.Place, TS.ItemLevelReq, TS.RecipeOwnLevel
local SpecOfLine, SpecOfLines = TS.SpecOfLine, TS.SpecOfLines
local RepOfLines, DataRep, ItemCached = TS.RepOfLines, TS.DataRep, TS.ItemCached

---------------------------------------------------------------- vendor prices for you (FRV-409, FRV-411)
-- A vendor price is saved as one character saw it at one visit (ForeverArtisan's Trade Contacts, R.vendorSeen). Two
-- things made it cheaper for that character, maybe not for you (or the other way round):
--   * reputation (FRV-409): a vendor whose faction the visitor was Honored with or above (reaction 6+) sold 10% cheaper;
--     Friendly gives no discount on Forever (FRV-400 measured the saved prices against the items' base prices)
--   * the Legacy perk Bartering (FRV-411): 5% off per rank (trade/Legacy.lua)
-- The price for you = seen x yours / the visitor's, each side the product of its two factors in percent (90 or 100 for
-- the reputation, 100 - 5 x rank for Bartering), so a character's own visit at its own standing and rank reads as saved,
-- and both factors are multiplied (how the game stacks them is not verified). A factor counts only where the visitor's
-- side is known (the reaction saved with the visit, the visitor's rank at the visit: FM.LegacyRankAt, a visit before
-- its first entry at that entry's rank); else it is left out on both sides and the saved price stands, which is under
-- what you pay when that visitor had a discount you lack. Your reaction to a vendor: the one
-- recorded when you last opened it (R.vendorRep[char][npc], FM.ReadMerchant), else the visit's own when it was yours;
-- none known: no discount. Trainers are never converted
local HONORED = 6       -- the reaction from which a vendor sells cheaper
local REP_PCT = 90      -- what such a vendor asks, in percent
local BARTER_PCT = 5    -- Bartering's discount per rank, in percent

-- An NPC's name as the saved lines keep it (no separators)
local function CleanName(name)
    if FM.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return (name:gsub("[,;]", ""))
end

-- A reaction (1 Hated to 8 Exalted) as a plain number, nil for anything else
local function Reaction(value)
    if FM.IsSecret(value) or type(value) ~= "number" or value < 1 or value > 8 then return nil end
    return value
end

-- The logged-in character's reaction to a vendor, recorded when it last opened it (nil: not since 1.116)
local function MyVendorReaction(npc)
    local r = npc and FM.R and FM.R()
    local all = r and type(r.vendorRep) == "table" and r.vendorRep
    local mine = all and all[FM.PlayerName()]
    return type(mine) == "table" and Reaction(mine[npc]) or nil
end

-- The factor that turns a price seen at one visit into yours: mul, div (price for you = seen x mul / div) and what
-- changed it (nil for nothing): { rep = { who, theirs, mine } when the reputation discount differs, barter = your
-- Bartering rank when it was counted and is above 0 }. visitor: the visitor's key (nil: not known, nothing counts);
-- own: the visit was yours; reaction: the vendor's to the visitor at the visit; t: the visit's time (epoch seconds).
-- The fourth value: the reputation part on your side in percent (90 or 100), nil when the reputation was not counted
-- (FRV-510: FM.RoutePriceAt reads a pattern's price again for the standing a reputation route reaches)
local function VisitFactor(npc, visitor, own, reaction, t)
    if not visitor then return 1, 1, nil, nil end
    local mul, div, adj, yoursPct = 1, 1, nil, nil
    if reaction then
        local mine = MyVendorReaction(npc)
        if mine == nil and own then mine = reaction end
        local theirs = reaction >= HONORED and REP_PCT or 100
        local yours = (mine and mine >= HONORED) and REP_PCT or 100
        mul, div, yoursPct = mul * yours, div * theirs, yours
        if theirs ~= yours then adj = { rep = { who = visitor, theirs = reaction, mine = mine } } end
    end
    local theirRank = FM.LegacyRankAt and FM.LegacyRankAt(visitor, "bartering", t)
    if theirRank then
        local myRank = FM.LegacyRankNow and FM.LegacyRankNow("bartering") or 0
        mul, div = mul * (100 - BARTER_PCT * myRank), div * (100 - BARTER_PCT * theirRank)
        if myRank > 0 then
            adj = adj or {}
            adj.barter = myRank
        end
    end
    return mul, div, adj, yoursPct
end
FM.VendorVisitFactor = VisitFactor -- for the tests

-- The grey lines a tooltip shows under a vendor price (an offer of FM.VendorUnit, FM.Sources().vendors or a route to
-- learn): the reputation's when it changed the price (FRV-409: "seen by Bankalt at Honored: 10% more for you"), and
-- your Bartering's when it lowered it (FRV-411: "With your Legacy perk Bartering (2/2): 10% off vendor prices"); nil
-- for each that does not apply
function FM.VendorPriceNotes(offer)
    if type(offer) ~= "table" then return nil, nil end
    local repText, barterText
    local rep = offer.repFrom
    if type(rep) == "table" then
        local theirsHonored = (rep.theirs or 0) >= HONORED
        repText = string.format("seen by %s at %s: %d%% %s for you", tostring(rep.who), FM.StandingName(rep.theirs),
            100 - REP_PCT, theirsHonored and "more" or "less")
        if not theirsHonored and rep.mine then repText = repText .. " (you are " .. FM.StandingName(rep.mine) .. ")" end
    end
    local rank = tonumber(offer.barter)
    if rank and rank > 0 then
        barterText = string.format("With your Legacy perk %s: %d%% off vendor prices",
            FM.LegacyPerkText and FM.LegacyPerkText("bartering", rank) or ("Bartering (" .. rank .. ")"), BARTER_PCT * rank)
    end
    return repText, barterText
end

-- The discount your Bartering gave a vendor price (an offer or a way to learn, as FM.VendorPriceNotes reads them), in
-- percent; nil where it gave none
function FM.BarterPct(offer)
    local rank = type(offer) == "table" and tonumber(offer.barter)
    if not rank or rank <= 0 then return nil end
    return BARTER_PCT * rank
end

-- The same as the plan's steps name it (FRV-477: "buy 20 Salt at Drac Roughcut (5c each, -5%)"): ", -5%"; "" for none
function FM.BarterSuffix(offer)
    local pct = FM.BarterPct(offer)
    return pct and string.format(", -%d%%", pct) or ""
end

-- What a way to learn a recipe costs once you stand at a reaction with its vendor (FRV-510: the standing a reputation
-- route reaches): a vendor pattern whose price counted your reaction (route.repPct, VisitFactor's fourth value) at the
-- vendor's 10% from Honored; any other way (a trainer, a pattern on the AH, a vendor price without a known reaction) at
-- its price as it is; nil without a price
function FM.RoutePriceAt(route, reaction)
    if type(route) ~= "table" or type(route.price) ~= "number" then return nil end
    if route.kind ~= "vendor" or not route.repPct then return route.price end
    local pct = (reaction or 0) >= HONORED and REP_PCT or 100
    return route.price * pct / route.repPct
end

-- What a vendor asks for an item besides gold (FRV-533), from ForeverArtisan_Contacts' cost list ({ { item = name,
-- amount = n } }): { { name, n, key } }, key through keyOf (nil for a name that is no known item); nil when the list
-- does not say it whole
function FM.VendorCosts(cost, keyOf)
    if type(cost) ~= "table" or not cost[1] then return nil end
    local out = {}
    for i, c in ipairs(cost) do
        local name, n = type(c) == "table" and c.item, type(c) == "table" and tonumber(c.amount)
        if type(name) ~= "string" or name == "" or not n or n <= 0 then return nil end
        out[i] = { name = name, n = n, key = keyOf and keyOf(name) or nil }
    end
    return out
end

-- What a way to learn is paid in (route.costs, FRV-533), for the texts: "30 Merchant's Favor", "15 Carved Centaur Totem
-- and 5s"; nil for one paid in gold alone
function FM.RouteCostsText(route)
    local costs = type(route) == "table" and route.costs
    if type(costs) ~= "table" then return nil end
    local parts = {}
    for i, c in ipairs(costs) do parts[i] = string.format("%d %s", c.n, c.name) end
    if (route.gold or 0) > 0 then parts[#parts + 1] = FM.FormatMoney(route.gold) end
    if not parts[2] then return parts[1] end
    return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- What a profession's recipe items are called
local RECIPE_WORD = { Blacksmithing = "plan", Mining = "plan", Leatherworking = "pattern", Tailoring = "pattern",
    Engineering = "schematic" }

-- Why Picks leaves a recipe out whose way to learn has no price: "its plan costs 30 Merchant's Favor at Stondry
-- Darkhammer" (FRV-533), "its plan only drops: Gilnid (The Deadmines)", "its recipe only comes from a quest: Costly
-- Menace (Alterac Mountains)" (FRV-535)
function FM.UnpricedRouteText(craft, route)
    local word = RECIPE_WORD[craft and craft.profName] or "recipe"
    if route.kind ~= "drop" then
        return string.format("its %s costs %s at %s", word, FM.RouteCostsText(route), route.npc or "a vendor")
    end
    local text = FM.DropText(route.sources, true)
    local quest = string_match(text, "^quest: (.+)$")
    if quest then return string.format("its %s only comes from a quest: %s", word, quest) end
    return string.format("its %s only drops: %s", word, text)
end

-- Whether a vendor offer was sold out when you opened the vendor (FRV-714): limited, with nothing in stock
function FM.SoldOut(offer)
    return type(offer) == "table" and offer.limited == 0
end

-- The subzone of a contact ("Trade District"), nil for none
local function Subzone(entry)
    local sub = entry.subzone
    return type(sub) == "string" and sub ~= "" and sub or nil
end

-- Contacts: vendor offers per item and the ways to learn a recipe (trainer / vendor pattern), at any
-- skill of your professions (BuildSources tells "learnable now" from "at a higher skill"). Each way to learn
-- carries the level needed to learn it (level, 0 = none, nil = not known yet): a trainer's from ForeverArtisan's
-- levelReq (GetTrainerServiceLevelReq), a vendor pattern's from its own levelReq (its item info at the merchant),
-- its item info now, else its own tooltip lines; a vendor pattern also the specialization its lines ask for (spec).
-- ForeverArtisan_Contacts saves a vendor's lines as the character that opened it saw them (seenBy, "Name-Realm"): a
-- pattern they call "Already known" is a way to learn for your other characters (FRV-354), knownTo names the one it
-- is not (RoutesFor); without seenBy it is no way for anyone, as before.
-- Every vendor price (an offer, a vendor pattern's price) is the logged-in character's (VisitFactor, FRV-409, FRV-411):
-- the visit is seenBy's at lastSeen, with the vendor's reaction to it; an entry without seenBy or reaction keeps its
-- saved price for that factor. offer.repFrom and offer.barter (route.barter) say what changed it
-- A vendor's pattern paid in items or in a currency (it.cost, FRV-533) is a way to learn without a price of its own
-- (price nil): costs = { { name, n, key } } (key: the item's, nil when the name is none the AddOn knows, as Merchant's
-- Favor is), gold = the gold asked on top. The pass prices it from the market where every cost has a price (row.learnPrices,
-- trade/calc/). Vendor offers (the materials) stay the gold-only ones. keyOf(name): an item's key by its name
-- The third result, opened: [NPC ID] = true for every vendor whose whole list is saved, whatever it sells (an innkeeper,
-- an armor or weapon merchant is saved with its crafting goods alone, craftOnly; a window closed early with what was read,
-- partial: an item missing there says nothing), and an offer's id, sub, side, by
-- and reaction (its NPC ID, its subzone, the visitor's faction and first name, its reaction to it): for the nearest
-- vendor of an item (FRV-650, trade/Places.lua)
-- The fourth result, met: [NPC ID] = true for every trainer whose list is saved: it teaches what that says and nothing else
-- (FRV-1321). A way to learn also carries its NPC's id, sub and zone, and by and reaction as an offer does: for the nearest
-- NPC that teaches a recipe (FM.LearnWays, trade/Places.lua)
-- A trainer of the other faction (FM.OtherSides, trade/Places.lua, FRV-898) is no way to learn; a vendor's pattern of it is
-- marked otherSide and left out of a recipe's ways (BuildSources): its lines still tell of a recipe learned otherwise
-- An offer with a stock limit that was sold out at your visit (limited 0, FRV-714) is in offers, never in unlimited, and
-- best only when the item has no other
-- pause: called after each trainer and vendor, where the work may wait for the next frame (FM.BuildSources, FRV-867);
-- ForeverArtisan writes its entries meanwhile, so they are listed first
local function ReadContacts(profSkill, keyOf, pause)
    local vendors, routes, opened, met = {}, {}, {}, {}
    local db = _G.ForeverArtisanContactsDB
    local entries = type(db) == "table" and db.entries
    if type(entries) ~= "table" then return vendors, routes, opened, met end
    local list = {}
    for _, entry in pairs(entries) do list[#list + 1] = entry end
    for _, entry in ipairs(list) do
        local otherSide = type(entry) == "table" and FM.OtherSides and FM.OtherSides(entry) or nil
        if type(entry) == "table" and entry.kind == "trainer" and not otherSide then
            local trainer = tonumber(entry.npcId)
            if trainer and List(entry.skills)[1] and not entry.partial then met[trainer] = true end
            for _, skill in ipairs(List(entry.skills)) do
                -- the profession as the client names it (FRV-433: "Lederverarbeitung 150" on a German client)
                local prof, req = string_match(tostring(skill.skillReq or ""), "^(.-)%s+(%d+)$")
                prof = ProfessionOf(prof)
                req = tonumber(req)
                if prof and req and skill.status ~= "used" and type(skill.name) == "string" then
                    if profSkill[prof] then
                        local list = routes[skill.name] or {}
                        routes[skill.name] = list
                        list[#list + 1] = { kind = "trainer", req = req, price = skill.priceCopper or 0, where = Place(entry),
                            npc = entry.name or entry.n, mapID = entry.mapID or entry.m, x = entry.x, y = entry.y,
                            level = tonumber(skill.levelReq) or 0, id = trainer, sub = Subzone(entry),
                            zone = entry.zone or entry.mapName, reaction = Reaction(entry.reaction),
                            by = type(entry.seenBy) == "string" and string_match(entry.seenBy, "^([^%-]+)") or nil }
                    end
                end
            end
        elseif type(entry) == "table" and entry.kind == "vendor" then
            local visitor = type(entry.seenBy) == "string" and string_match(entry.seenBy, "^([^%-]+)") or nil
            -- the visit's prices for you: the same factor for every item of the vendor (the visitor's own key for its
            -- history: the logged-in character's is FM.PlayerName(), another's its first name)
            local own = visitor ~= nil and visitor == FM.PlayerFirstName()
            local mul, div, adj, repPct = VisitFactor(CleanName(entry.name), own and FM.PlayerName() or visitor, own,
                Reaction(entry.reaction), tonumber(entry.lastSeen))
            local npcId, sub = tonumber(entry.npcId), Subzone(entry)
            if npcId and List(entry.items)[1] and not entry.craftOnly and not entry.partial then opened[npcId] = true end
            for _, it in ipairs(List(entry.items)) do
                local id, price = it.itemId, it.priceCopper
                local hasCurrency = it.cost ~= nil and it.cost ~= "" and it.cost ~= 0
                local gold = type(price) == "number" and price > 0
                local paid = gold and not hasCurrency -- for gold alone
                local key = id and tostring(id) or nil
                -- the units left at the visit: 0 = sold out then, still a limited offer (FRV-714); only none saved or a
                -- negative number is no limit
                local limited = it.limited
                if type(limited) ~= "number" or limited < 0 then limited = nil end
                if gold then price = price * mul / div end
                if id and paid then
                    local stack = (type(it.stack) == "number" and it.stack > 0) and it.stack or 1
                    -- zone: the zone's name, for a vendor without a mapID (FM.OfferMap, trade/Places.lua)
                    local offer = { unit = price / stack, price = price, stack = stack, where = Place(entry), limited = limited,
                        npc = entry.name, mapID = entry.mapID or entry.m, x = entry.x, y = entry.y, zone = entry.zone or entry.mapName,
                        repFrom = adj and adj.rep, barter = adj and adj.barter,
                        id = npcId, sub = sub, side = entry.faction, by = visitor, reaction = Reaction(entry.reaction) }
                    local v = vendors[key]
                    if not v then
                        v = { offers = {} }
                        vendors[key] = v
                    end
                    v.offers[#v.offers + 1] = offer
                    -- the cheapest one; one that was sold out only while every other was too (FRV-714)
                    local best = v.best
                    if best and FM.SoldOut(best) ~= FM.SoldOut(offer) then
                        if FM.SoldOut(best) then v.best = offer end
                    elseif not best or offer.unit < best.unit or (best.limited and not limited and offer.unit <= best.unit) then
                        v.best = offer
                    end
                    if not limited and (not v.unlimited or offer.unit < v.unlimited.unit) then
                        v.unlimited = offer
                    end
                end
                if id and (paid or hasCurrency) then
                    -- a recipe to learn; one the visitor knew already, for your other characters (FRV-354). The item's
                    -- kind, "Already known" and the skill it asks for are read in any client language (FRV-433), the
                    -- recipe it teaches by its item ID (FRV-458: its spell, named as ForeverArtisan names it)
                    local recipe, spell = RecipeOfPattern(id, it.name)
                    if recipe and IsPattern(it.type, id) then
                        local text = Joined(it.requires) .. "\n" .. Joined(it.tooltip)
                        -- knownTo: the visitor's name, false when no visitor is saved (no way for anyone)
                        local knownTo
                        if string_find(text, Known(), 1, true) then knownTo = visitor or false end
                        if knownTo ~= false then
                            for prof in pairs(profSkill) do
                                -- the client's data by item ID first (FRV-359), else its requirement line
                                local req = (FM.PatternSkill and FM.PatternSkill(key, prof)) or SkillInText(text, prof)
                                -- paid in items or a currency (FRV-533): no price here, its gold part apart
                                local costs = req and hasCurrency and FM.VendorCosts(it.cost, keyOf) or nil
                                if req and (paid or costs) then
                                    local list = routes[recipe] or {}
                                    routes[recipe] = list
                                    -- prof, pattern and lines: a recipe ForeverArtisan does not list is built from its
                                    -- pattern's saved lines (FRV-199, PatternRecipe)
                                    -- rep: it needs a reputation; repReq: which (FRV-246), when the client's data or
                                    -- its lines name the faction (FRV-458: the data first)
                                    local lines = List(it.tooltip)
                                    local dataRep, hasRep = DataRep(id)
                                    local repReq, unnamed = RepOfLines(lines[1] and lines or List(it.requires))
                                    repReq = dataRep or repReq
                                    -- spec: by the recipe's spell when the data knows it (FM.RecipeSpec), else its lines
                                    local spec
                                    if spell then spec = FM.RecipeSpec(spell) else spec = SpecOfLines(it.requires, it.tooltip) end
                                    list[#list + 1] = { kind = "vendor", req = req, where = Place(entry),
                                        price = paid and price or nil, costs = costs, gold = costs and (gold and price or 0) or nil,
                                        limited = limited, repReq = repReq,
                                        rep = (repReq or unnamed or hasRep or string_find(text, "with this faction", 1, true)) and true or nil,
                                        npc = entry.name, mapID = entry.mapID or entry.m, x = entry.x, y = entry.y,
                                        id = npcId, sub = sub, zone = entry.zone or entry.mapName, by = visitor,
                                        reaction = Reaction(entry.reaction),
                                        level = tonumber(it.levelReq) or ItemLevelReq(id) or RecipeOwnLevel(List(it.tooltip)),
                                        spec = spec, prof = prof, pattern = key, spell = spell,
                                        lines = lines, knownTo = knownTo, otherSide = otherSide,
                                        -- what your standing and Bartering changed: the gold only
                                        repFrom = gold and adj and adj.rep or nil, barter = gold and adj and adj.barter or nil,
                                        repPct = paid and repPct or nil }
                                end
                            end
                        end
                    end
                end
            end
        end
        if pause then pause() end
    end
    return vendors, routes, opened, met
end

-- The ways to learn as one character has them (first: its first name): without a vendor's pattern that the vendor
-- showed that character as "Already known" (route.knownTo, FRV-354); a recipe left without a way has none. A namesake
-- on another realm of the account counts as that character (seenBy's realm is not compared): it loses the route, as
-- every character did before 1.99.5
local function RoutesFor(routes, first)
    local out = {}
    for recipeName, list in pairs(routes) do
        local mine = list
        for i, route in ipairs(list) do
            if route.knownTo and route.knownTo == first then
                mine = {}
                for k = 1, i - 1 do mine[#mine + 1] = list[k] end
                for k = i + 1, #list do
                    if list[k].knownTo ~= first then mine[#mine + 1] = list[k] end
                end
                break
            end
        end
        if mine[1] then out[recipeName] = mine end
    end
    return out
end

-- Recipe items seen on the AH, so "learn" can point at a pattern to buy: { bySpell = { [recipe spell] = key }, byName =
-- { [recipe name] = key } } (FRV-458: by the spell its item ID teaches, named as ForeverArtisan names it; an item the
-- client's data does not have by its English name). Read with ByRecipe
local function PatternKeys()
    local out = { bySpell = {}, byName = {} }
    for key, name in pairs(FM.R().names or {}) do
        local recipe, spell = RecipeOfPattern(key, name)
        if spell then out.bySpell[spell] = key end
        if recipe then out.byName[recipe] = key end
    end
    return out
end

-- Skill a recipe item asks for: the client's own data (FM.PatternSkill, FRV-359: known for every pattern of the build
-- the data was made from, whether the client has loaded the item or not), else read from its tooltip ("Requires
-- Leatherworking (200)", or the profession's name in the client's language, FRV-433); nil until the client has the
-- item (it is requested then, and its answer kept for the session: FM.AwaitAnswer) and for one that names no skill
local reqCache = {} -- [itemID]
local function SkillCame(id, profName)
    local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
    local complete = false
    if ok and type(data) == "table" and type(data.lines) == "table" then
        for _, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) == "string" and not FM.IsSecret(text) then
                local req = SkillInText(text, profName)
                if req then
                    reqCache[id] = req
                    return true
                end
                if string_find(text, "^Use: Teaches") then complete = true end
            end
        end
        if data.lines[1] and ItemCached(id) then complete = true end
    end
    if complete then return false end
    return nil
end
local function PatternReq(key, profName)
    local id = tonumber(key)
    if id and reqCache[id] then return reqCache[id] end
    local known = FM.PatternSkill and FM.PatternSkill(key, profName)
    if known then return known end
    if not (id and C_TooltipInfo and C_TooltipInfo.GetItemByID) or FM.Answered(id, SkillCame, profName) then return nil end
    if SkillCame(id, profName) then return reqCache[id] end
    FM.AwaitAnswer(id, SkillCame, profName)
    FM.LoadItemData(id)
    return nil
end

-- The level needed to learn a pattern on the AH: its own item info, else its own tooltip lines (never the made
-- item's); nil while the client has neither
local function PatternLevel(key)
    local level = ItemLevelReq(key)
    if level then return level end
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    local id = tonumber(key)
    if not (api and id) then return nil end
    local ok, data = pcall(api, id)
    if not (ok and type(data) == "table" and type(data.lines) == "table") then return nil end
    local lines = {}
    for i, line in ipairs(data.lines) do lines[i] = type(line) == "table" and line.leftText or "" end
    return RecipeOwnLevel(lines)
end

-- The specialization a pattern on the AH asks for: by the spell its item ID teaches (FRV-458, FM.RecipeSpec), else from
-- its own tooltip lines (FRV-110): its name, false for none, nil while the client has not loaded the item (none is only
-- kept once its name is known, so its lines are complete)
local patternSpecs = {}
local function PatternSpec(key)
    local cached = patternSpecs[key]
    if cached ~= nil then return cached end
    local spell = PatternSpell(key)
    if spell then
        patternSpecs[key] = FM.RecipeSpec(spell) or false
        return patternSpecs[key]
    end
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    local id = tonumber(key)
    if not (api and id) then return nil end
    local ok, data = pcall(api, id)
    if not (ok and type(data) == "table" and type(data.lines) == "table") then return nil end
    for _, line in ipairs(data.lines) do
        local spec = SpecOfLine(type(line) == "table" and line.leftText)
        if spec then
            patternSpecs[key] = spec
            return spec
        end
    end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local named, name = false, nil
    if getInfo then named, name = pcall(getInfo, id) end
    if named and type(name) == "string" and not FM.IsSecret(name) then patternSpecs[key] = false end
    return false
end

-- The specialization a recipe still to learn needs (FRV-110), nil for none: what one of its vendor patterns (of its
-- spell, FRV-458) or its pattern on the AH ask for, else FM.RecipeSpec by its spell ID
local function RecipeSpecOf(r, recipeName, routes, patternKey)
    for _, route in ipairs(routes[recipeName] or {}) do
        if route.spec and SameRecipe(r, route.spell) then return route.spec end
    end
    local spec = patternKey and PatternSpec(patternKey)
    if spec then return spec end
    return FM.RecipeSpec(r.id)
end

-- Handed on to the files after this one
TS.CleanName, TS.Reaction, TS.VisitFactor, TS.ReadContacts = CleanName, Reaction, VisitFactor, ReadContacts
TS.RoutesFor, TS.PatternKeys, TS.PatternReq, TS.PatternLevel = RoutesFor, PatternKeys, PatternReq, PatternLevel
TS.PatternSpec, TS.RecipeSpecOf = PatternSpec, RecipeSpecOf

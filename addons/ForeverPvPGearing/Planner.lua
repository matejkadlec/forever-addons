local _, ns = ...

-- The plan in the game (FRV-680): it gathers what Plan.lua works with (what the items are worth, by the Pawn AddOn's
-- scale or the built-in weights, the character and its rates), makes the plan again when something changed, and has
-- /fpg plan, pin, unpin, skip, weights, trinket, picks and enchants. The plan of a character that is not played is made of
-- its saved state (ns.PlanOf, FRV-692). After a change it tells the window, the merchant's highlight and the alerts
-- (ns.OnPlanChanged). Pawn's functions are looked up when they are called, each in pcall: the
-- AddOn works without Pawn.

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret

local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local setmetatable = setmetatable
local tonumber = tonumber
local type = type
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- The plan is made again when it is asked for after a change, and at least this often (its waits get shorter)
local OLD = 60
-- The plan of another character, whose saved state does not change, only this often
local OLD_OTHERS = 600
-- Those who show the plan are told this long after a change (the changes of a moment come together), in a fight and in
-- a battleground not more often than this
local TELL_AFTER, TELL_AFTER_BUSY = 0.5, 5
-- A value that is still missing is asked for again after this many seconds, this many times
local MISSING_AFTER, MISSING_TRIES = 1, 10
-- An item the game fails to load this often is one it does not have
local LOAD_FAILS = 3
-- /fpg plan shows this many steps after the aim
local SHOWN_STEPS = 5
-- and this many of the picks not bought with Honor
local SHOWN_PICKS = 5
-- What the game has not loaded yet is asked for this often, then the plan goes without it
local LOAD_TRIES, LOAD_WAIT = 10, 0.5
local WEEK = 7 * 24 * 3600
-- The slot of the bow or gun worn
local RANGED = 18

-- [worn slot] = its name in Data/Items.lua; the hands go by the item (HAND_SLOTS)
local WORN_SLOTS = { "head", "neck", "shoulder", nil, "chest", "waist", "legs", "feet", "wrist", "hands", "finger",
    "finger", "trinket", "trinket", "back" }
WORN_SLOTS[RANGED] = "ranged"
local HAND_SLOTS = { INVTYPE_2HWEAPON = "twohand", INVTYPE_WEAPON = "onehand", INVTYPE_WEAPONMAINHAND = "mainhand",
    INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_SHIELD = "shield", INVTYPE_HOLDABLE = "held" }
-- [a set bonus's or an enchant's stat] = Pawn's name for it
local PAWN_STATS = { ITEM_MOD_AGILITY_SHORT = "Agility", ITEM_MOD_STAMINA_SHORT = "Stamina",
    ITEM_MOD_ATTACK_POWER_SHORT = "Ap", ITEM_MOD_SPELL_POWER_SHORT = "SpellPower",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SpellDamage", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "Healing",
    STRENGTH = "Strength", AGILITY = "Agility", STAMINA = "Stamina", INTELLECT = "Intellect", SPIRIT = "Spirit",
    ARMOR = "Armor", ATTACK_POWER = "Ap", RANGED_ATTACK_POWER = "Rap", SPELL_POWER = "SpellPower",
    SPELL_DAMAGE_DONE = "SpellDamage", SPELL_HEALING_DONE = "Healing", MANA_REGENERATION = "Mp5",
    RANGED_DPS = "RangedDps", MELEE_DPS = "MeleeDps", CRIT_RATING = "CritRating", HIT_RATING = "HitRating",
    HASTE_RATING = "HasteRating", DODGE_RATING = "DodgeRating", FIRE_RESISTANCE = "FireResist",
    FROST_RESISTANCE = "FrostResist", NATURE_RESISTANCE = "NatureResist", SHADOW_RESISTANCE = "ShadowResist",
    ARCANE_RESISTANCE = "ArcaneResist", FIRE_DAMAGE = "FireSpellDamage", FROST_DAMAGE = "FrostSpellDamage",
    ARCANE_DAMAGE = "ArcaneSpellDamage", SHADOW_DAMAGE = "ShadowSpellDamage", NATURE_DAMAGE = "NatureSpellDamage",
    HOLY_DAMAGE = "HolySpellDamage", SPELL_CRIT_PERCENT = "SpellCritRating", SPELL_HIT_PERCENT = "SpellHitRating",
    SPELL_HASTE_PERCENT = "SpellHasteRating" }
-- The stats of a Pawn scale that tell how its owner fights. Attack power and plain weapon damage are two kinds'
local LEANINGS = { melee = { "Strength", "MeleeDps", "FeralAp", "Ap", "Dps" }, ranged = { "RangedDps", "Rap", "Ap", "Dps" },
    magic = { "SpellDamage", "Healing", "SpellPower" } }

--------------------------------------------------------------------------------
-- What values the items: a Pawn scale or a built-in profile
--------------------------------------------------------------------------------

-- The first two values of a Pawn function, nil when Pawn is not loaded or the call fails
local function Pawn(name, ...)
    local fn = _G[name]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, first, second = pcall(fn, ...)
    if ok then
        return first, second
    end
    return nil
end

-- Pawn's visible scales in its order: { { scale, text }, ... }, empty without Pawn
local function PawnScales()
    local scales = {}
    local list = Pawn("PawnIsReady") and Pawn("PawnGetAllScalesEx")
    for _, scale in ipairs(type(list) == "table" and list or {}) do
        if type(scale) == "table" and scale.IsVisible and type(scale.Name) == "string" then
            scales[#scales + 1] = { scale = scale.Name,
                text = type(scale.LocalizedName) == "string" and scale.LocalizedName or scale.Name }
        end
    end
    return scales
end

-- Every way to value the items: Pawn's scales, then the built-in profiles ({ profile, text })
local function AllWeights()
    local all = PawnScales()
    for _, profile in ipairs(ns.WEIGHTS_ORDER) do
        all[#all + 1] = { profile = profile, text = L.PROFILES[profile] }
    end
    return all
end

-- The one in use: the player's choice (char.weights), else Pawn's scale with PvP in its name or its first, else the
-- class's profile. default = true for the class's profile nobody chose
local function Weights(char)
    local all, chosen = AllWeights(), type(char.weights) == "table" and char.weights or {}
    local pvp
    for _, weights in ipairs(all) do
        if (chosen.scale and weights.scale == chosen.scale) or (chosen.profile and weights.profile == chosen.profile) then
            return weights
        end
        pvp = pvp or (weights.scale and weights.text:lower():find("pvp", 1, true) and weights)
    end
    if all[1].scale then
        return pvp or all[1]
    end
    local profile = ns.CLASS_WEIGHTS[char.class or ""] or ns.WEIGHTS_ORDER[1]
    return { profile = profile, text = L.PROFILES[profile], default = true }
end

-- For the settings page: every way to value the items, and the one in use (nil while the game does not tell who the
-- character is)
ns.WeightsList = AllWeights
function ns.CurrentWeights()
    local char = ns.GetCharacter()
    return char and Weights(char) or nil
end

-- The player's own choice (an entry of ns.WeightsList) and, when it is not there now (a Pawn scale deleted, hidden, or
-- Pawn off), its name instead; nothing while the AddOn chooses
function ns.ChosenWeights()
    local char = ns.GetCharacter()
    local chosen = char and type(char.weights) == "table" and char.weights
    if not (chosen and (chosen.scale or chosen.profile)) then
        return nil
    end
    local now = Weights(char)
    if (chosen.scale and now.scale == chosen.scale) or (chosen.profile and now.profile == chosen.profile) then
        return now
    end
    return nil, tostring(chosen.scale or chosen.profile)
end

-- [weights] = { [link or reward] = its value }: the values known, by the Pawn scale or the profile they were made with
local valuesBy = {}
-- [item] = true: asked of the game, not there yet
local loading = {}
-- [item] = how often the game failed to load it
local failed = {}

-- Whether an item without a value is one the game does not have
local function IsGone(id)
    return (failed[id] or 0) >= LOAD_FAILS
end

local function KnownValues(weights)
    local key = weights.scale and "scale " .. weights.scale or weights.profile
    valuesBy[key] = valuesBy[key] or {}
    return valuesBy[key]
end

-- What an item is worth (a reward's ID or a link, its enchant not counted), nil while the game has not loaded it
local function ValueOf(item, weights, ranged)
    local values = KnownValues(weights)
    if values[item] then
        return values[item]
    end
    local id, link = type(item) == "number" and item or ns.LinkItem(item), item
    if not id then
        return nil
    end
    local ok, _, full = pcall(C_Item and C_Item.GetItemInfo, item)
    if not ok or IsSecret(full) or type(full) ~= "string" then
        if not loading[id] and not IsGone(id) then
            loading[id] = true
            ns.Ask(C_Item and C_Item.RequestLoadItemDataByID, id)
        end
        return nil
    elseif link == id then
        link = full
        -- a plan with every value has every name too
        ns.ReadItem(id)
    end
    local stats, value = ns.Ask(C_Item.GetItemStats, (link:gsub("(item:%d+:)%d*", "%1", 1))), 0
    if type(stats) ~= "table" then
        stats = {}
    end
    if weights.profile then
        value = ns.StatsValue(stats, ns.WEIGHTS[weights.profile].stats, ranged)
    elseif next(stats) then
        -- the second value is the one without the enchant; nil while Pawn has not read the item yet
        local data = Pawn("PawnGetItemData", link)
        local with, without = Pawn("PawnGetSingleValueFromItem", type(data) == "table" and data or nil, weights.scale)
        value = type(data) == "table" and (tonumber(without) or tonumber(with))
        if not value then
            return nil
        end
    end
    loading[id], values[item] = nil, value
    return value
end

-- What a list of stats by Pawn's names is worth by one of its scales
local function ScaleWorth(list, scale)
    return tonumber((Pawn("PawnGetItemValue", list, nil, nil, scale, false, false, true))) or 0
end

-- What stats are worth, for the set bonuses and the enchants
local function StatsWorth(stats, weights)
    if weights.profile then
        return ns.StatsValue(stats, ns.WEIGHTS[weights.profile].stats)
    end
    local named, split = {}, {}
    for stat, amount in pairs(stats) do
        local name = PAWN_STATS[stat]
        -- Pawn counts a rating by the percent here, as the items' tooltips do
        amount = amount / (ns.RATINGS[stat] or 1)
        if name then
            named[name] = amount
            -- a scale may know spell power only as its two halves
            if name == "SpellPower" then
                split.SpellDamage, split.Healing = amount, amount
            else
                split[name] = amount
            end
        end
    end
    return math_max(ScaleWorth(named, weights.scale), ScaleWorth(split, weights.scale))
end

-- The built-in profile that fights as a Pawn scale does, by the highest of its weights for each kind of attack: the
-- class's own when that is its kind too, or when the scale says nothing
local function ScaleProfile(scale, class)
    local function Weight(stat)
        return ScaleWorth({ [stat] = 1 }, scale)
    end
    local function Leaning(kind)
        local most = 0
        for _, stat in ipairs(LEANINGS[kind]) do
            most = math_max(most, Weight(stat))
        end
        return most
    end
    local usual = ns.CLASS_WEIGHTS[class]
    local kind = ns.FighterOf(usual)
    local most = Leaning(kind)
    for _, other in ipairs({ "melee", "ranged", "magic" }) do
        local weight = Leaning(other)
        if weight > most then
            kind, most = other, weight
        end
    end
    if kind == ns.FighterOf(usual) then
        return usual
    elseif kind == "melee" then
        return Weight("Agility") > Weight("Strength") and "agility" or "strength"
    elseif kind == "magic" then
        return Weight("Healing") > Weight("SpellDamage") and "healer" or "caster"
    end
    return "ranged"
end

-- { [a spell chance of ns.ENCHANTS] = true } for those a Pawn scale weighs by themselves. On Forever Pawn keeps the higher
-- of the two weights under the plain name (PawnCorrectScaleErrors): then there is none here
local function OwnSpellChances(scale)
    local own = {}
    for _, stat in ipairs({ "SPELL_CRIT_PERCENT", "SPELL_HIT_PERCENT", "SPELL_HASTE_PERCENT" }) do
        own[stat] = ScaleWorth({ [PAWN_STATS[stat]] = 1 }, scale) ~= 0 or nil
    end
    return own
end

-- The set bonuses' worth ({ [spell] = worth }) for a class, and how the points of these weights compare with those of
-- a built-in profile (Pawn's can be on any scale; nil: the class's), for what has a flat worth
local function BonusWorth(weights, class, faction, builtIn)
    local worth, ours, theirs, flat = {}, 0, 0, {}
    local profile = { profile = weights.profile or builtIn or ns.CLASS_WEIGHTS[class] }
    for _, set in pairs(ns.SETS) do
        if ns.IsForClass(set.pieces[1], class, faction) then
            for _, bonus in ipairs(set.bonuses) do
                if bonus.stats then
                    worth[bonus.spell] = StatsWorth(bonus.stats, weights)
                    ours, theirs = ours + worth[bonus.spell], theirs + StatsWorth(bonus.stats, profile)
                else
                    flat[bonus.spell] = true
                end
            end
        end
    end
    local factor = ours > 0 and theirs > 0 and ours / theirs or 1
    for spell in pairs(flat) do
        worth[spell] = ns.FLAT_BONUS * factor
    end
    return worth, factor
end

-- What ns.RankEnchants needs to value enchants for this character with the weights in use, and those weights; nil while
-- the game does not tell the class and faction
function ns.EnchantBasis()
    local char = ns.GetCharacter()
    if not (char and char.class and char.faction) then
        return nil
    end
    local weights = Weights(char)
    local by = { class = char.class, profile = weights.profile }
    if weights.scale then
        by.profile, by.own = ScaleProfile(weights.scale, char.class), OwnSpellChances(weights.scale)
        by.worth = function(stats)
            return StatsWorth(stats, weights)
        end
    end
    local _, factor = BonusWorth(weights, char.class, char.faction, by.profile)
    by.factor = factor
    return by, weights
end

--------------------------------------------------------------------------------
-- The plan of a character
--------------------------------------------------------------------------------

-- The name in Data/Items.lua of the slot an item is worn in, nil for one without (the shirt)
function ns.WornSlot(slot, item)
    local name = WORN_SLOTS[slot]
    if not name then
        local ok, _, _, _, place = pcall(C_Item and C_Item.GetItemInfoInstant, item)
        name = ok and not IsSecret(place) and HAND_SLOTS[place or ""] or nil
    end
    return name
end

-- What is worn, each with its slot and value; nil for one still loading
local function WornValues(char, weights)
    local worn = {}
    for slot, link in pairs(char.worn or {}) do
        local item = ns.LinkItem(link)
        local name = item and ns.WornSlot(slot, item)
        if name then
            worn[#worn + 1] = { slot = name, item = item, value = ValueOf(link, weights, name == "ranged") }
        end
    end
    return worn
end

-- Pawn tells by this call that a scale was changed, shown or hidden
local hooked = false
local function HookPawn()
    if not hooked and type(_G.PawnResetTooltips) == "function" and hooksecurefunc then
        hooked = true
        hooksecurefunc("PawnResetTooltips", function()
            valuesBy = {}
            ns.PlanChanged()
        end)
    end
end

-- The character's picks not bought with Honor (FRV-683) as ns.MakePlan takes them, without those the game does not know,
-- and how many of them still load or wait for their quest. held: with the bank, pays: what counts for getting them, factor: as BonusWorth gives it
local function PickList(char, held, pays, weights, factor)
    local picks, pending = {}, 0
    -- the kind of the ranged weapon worn: which ammo it takes
    local weapon = ns.LinkItem((char.worn or {})[RANGED])
    local _, kind = pcall(function()
        return select(7, C_Item.GetItemInfoInstant(weapon))
    end)
    kind = weapon and not IsSecret(kind) and type(kind) == "number" and kind or nil
    local profile = weights.profile or ns.CLASS_WEIGHTS[char.class]
    for _, id in ipairs(ns.PicksOf(char.class, char.faction)) do
        local pick = ns.PICKS[id]
        local value = ValueOf(id, weights, pick.slot == "ranged")
        -- a quest never read before may be done already: right after a login the client does not tell yet
        if pick.source == "quest" and char == ns.GetCharacter() and not ns.QuestsKnown()
            and not (char.quests or {})[pick.quest[char.faction]] then
            pending = pending + 1
        elseif value then
            picks[#picks + 1] = { id = id, slot = pick.slot, value = value + ns.PickFlat(id, profile) * factor,
                owned = (held[id] or 0) > 0, unique = pick.unique or (pick.quest and pick.quest[char.faction]),
                effect = pick.effect, unfit = kind ~= nil and pick.weapons ~= nil and not pick.weapons[kind],
                progress = ns.PickProgress(id, char.faction, char, pays, ns.GetStore().picks) }
        elseif not IsGone(id) then
            pending = pending + 1
        end
    end
    return picks, pending
end

-- The state ns.MakePlan needs, nil while the game does not tell the class and faction. Also info = { weights, loading =
-- the items without a value yet, pending = the picks without one, rates, paceEstimate, pace, weekHours, week =
-- ns.OpenWeek, state = the first }. other: the name of a character that is not played: only its saved state counts, as of
-- its last reading, and nothing is written into it
local function State(char, other)
    if not (char.class and char.faction) then
        return nil
    end
    HookPawn()
    local weights = other and ns.SavedWeights(char, type(_G.PawnIsReady) == "function")
        or Weights(char)
    local games, now, weekEnd = ns.Games(char), ns.Now(), ns.WeekEnd()
    -- its hours and Rank Points a week are those it had when it was played last
    local seen = other and char.time or now
    local db = ns.GetDBOf(other, not other)
    local rank = char.rank
    if other then
        rank = ns.RankNow(rank, char.time, (ns.GetCharacter() or {}).rank, weekEnd)
    end
    local rates = ns.AllRates(games, not db.leaveCapped)
    local info = { weights = weights, rates = rates, loading = 0, pending = 0,
        weekHours = (ns.WeekHours(games, seen)) }
    local pace, weeks = ns.CharacterPace(char, seen)
    info.pace, info.paceEstimate = ns.PlanPace(rates, rank, info.weekHours, pace, weeks, ns.TurnInPace(char, seen))
    info.week = ns.OpenWeek(char, ns.SeasonWeek(weekEnd))
    -- what lies in the bank is owned either way, but pays for the plan only while it counts
    local owned, held = ns.OwnedRewards(char), ns.HeldItems(char)
    local pays, reading = ns.HeldItems(char, not db.countBank), ns.GameReading(char, not db.countBank)
    -- a pin counts until it is bought, and only while this class and faction can have it: a character can change its faction
    local pin = char.pin
    if pin and (owned[pin] or not (ns.IsForClass(pin, char.class, char.faction)
        or ns.IsPickFor(pin, char.class, char.faction))) then
        pin = nil
        if not other then
            char.pin = nil
        end
    end
    local state = { class = char.class, faction = char.faction, values = {}, owned = owned, seals = {},
        honor = reading.honor, honorCap = reading.honorCap, marks = reading.marks, money = ns.Number(char.money),
        pace = info.pace,
        weekHours = info.weekHours, weekLeft = 1, prices = ns.GetStore().prices,
        play = ns.PlayRates(rates, rank, ns.MarkWorth(char, ns.GetStore().rewards, not other and ns.IsQuestDone or nil)),
        trinketFirst = db.trinketFirst, noEpics = not db.aimEpics, pin = pin, skip = char.skip }
    if other then
        state.dual = ns.HoldsTwoWeapons(char)
    else
        state.dual = ns.Ask(CanDualWield) == true
    end
    for id, item in pairs(ns.ITEMS) do
        if ns.IsForClass(id, char.class, char.faction) then
            local value = ValueOf(id, weights, item.slot == "ranged")
            info.loading = info.loading + ((value or IsGone(id)) and 0 or 1)
            -- the PvP trinket's stats do not count, it is only asked for: the plan names it
            if not item.essential then
                state.values[id] = value
            end
        end
    end
    state.worn = WornValues(char, weights)
    for _, worn in ipairs(state.worn) do
        info.loading = info.loading + ((worn.value or IsGone(worn.item)) and 0 or 1)
    end
    for slot, seal in pairs(ns.SEALS) do
        state.seals[slot] = (pays[seal.item] or 0) > 0 or nil
    end
    local factor
    state.bonus, factor = BonusWorth(weights, char.class, char.faction)
    state.trinketValue = ns.TRINKET_VALUE * factor
    if db.includePicks then
        state.picks, info.pending = PickList(char, held, pays, weights, factor)
        local profile = weights.profile or ns.CLASS_WEIGHTS[char.class]
        for _, worn in ipairs(state.worn) do
            -- one that is worn is worth as much as in the list
            if ns.PICKS[worn.item] and worn.value then
                worn.value = worn.value + ns.PickFlat(worn.item, profile) * factor
            end
        end
    end
    if rank then
        state.rank, state.rankTotals = rank, {}
        for level, total in ipairs(ns.RANK_TOTALS) do
            local told = ns.Number(ns.Ask(C_MajorFactions and C_MajorFactions.GetTotalReputationForRenownLevel,
                ns.RANK_FACTION, level))
            -- 0: the client has not loaded the ranks yet
            state.rankTotals[level] = told and told > 0 and told or total
        end
    end
    if weekEnd then
        state.weekLeft = math_min(1, (weekEnd - now) / WEEK)
    end
    info.state = state
    return state, info
end

local plan, planInfo, made
local changed = true
-- The plans of the other characters, by their tables: { plan, info, made = when, changes, loads = the counts then }, the
-- count of the changes that concern them and that of the items loaded since, which only a plan without all values needs
local others, changes, loads = setmetatable({}, { __mode = "k" }), 0, 0
-- Who is told after a change, whether that is due already, and how often missing values were asked for since one
local listeners = {}
local telling, missingTries = false, 0

-- Call listener(plan, info, loading) some moments after every change of what the plan is made of, with the new plan (nil
-- while there is none). loading: values are still missing and it will be called again
function ns.OnPlanChanged(listener)
    listeners[#listeners + 1] = listener
end

local Tell

-- The merchant window is told too (Vendor.lua comes before this file)
ns.OnPlanChanged(ns.UpdateHighlights)

local function TellAfter(delay)
    if not telling then
        telling = true
        C_Timer.After(delay, Tell)
    end
end

Tell = function()
    telling = false
    local now, info = ns.GetPlan()
    -- what Pawn has not read yet comes without an event
    local again = info ~= nil and info.loading + info.pending > 0 and missingTries < MISSING_TRIES
    for _, listener in ipairs(listeners) do
        listener(now, info, again)
    end
    if again then
        missingTries, changed = missingTries + 1, true
        TellAfter(MISSING_AFTER)
    end
end

-- Something the plan is made of changed: the next one asking for it gets a new one, and those who show it are told. own:
-- it is only this character's, the plans of the others stay
function ns.PlanChanged(own)
    changed, missingTries = true, 0
    if own then
        TellAfter((InCombatLockdown() or ns.InBattleground()) and TELL_AFTER_BUSY or TELL_AFTER)
    else
        ns.OthersChanged()
    end
end

-- Only the plans of the other characters are due again: a set of settings changed that the played one may not use
function ns.OthersChanged()
    changes = changes + 1
    TellAfter((InCombatLockdown() or ns.InBattleground()) and TELL_AFTER_BUSY or TELL_AFTER)
end

-- This character's plan (ns.MakePlan) and its info (State); nil while the game does not tell the class and faction.
-- It is made again after a change, after a minute, and always when now is true
function ns.GetPlan(now)
    local char, time = ns.GetCharacter(), ns.Now()
    if not char then
        return nil
    end
    if made and not now and not changed and time - made < OLD then
        return plan, planInfo
    end
    local begun, state = ns.Ask(debugprofilestop), nil
    state, planInfo = State(char)
    plan = state and ns.MakePlan(state)
    made, changed = time, false
    if planInfo and begun then
        planInfo.took = debugprofilestop() - begun
    end
    return plan, planInfo
end

-- The plan and info of any saved character, by its key; nil when what is saved of it is not enough (ns.NeedsLogin)
function ns.PlanOf(key)
    local char = ns.GetStore().characters[key]
    if type(char) ~= "table" then
        return nil
    elseif char == ns.GetCharacter() then
        return ns.GetPlan()
    elseif ns.NeedsLogin(char) then
        return nil
    end
    local known, time = others[char], ns.Now()
    if not known or known.changes ~= changes or time - known.made >= OLD_OTHERS
        or known.loads ~= loads and known.info.loading + known.info.pending > 0 then
        local _, name = ns.KeyParts(key)
        local state, info = State(char, name)
        known = { plan = ns.MakePlan(state), info = info, made = time, changes = changes, loads = loads }
        others[char] = known
    end
    return known.plan, known.info
end

-- Call done(plan, info) when every item's value is there, or after some seconds without the rest
local function WhenLoaded(done, tries)
    ns.ReadCharacter()
    local now, info = ns.GetPlan(true)
    if info and info.loading + info.pending > 0 and (tries or 1) < LOAD_TRIES then
        C_Timer.After(LOAD_WAIT, function()
            WhenLoaded(done, (tries or 1) + 1)
        end)
    elseif now then
        done(now, info)
    else
        ns.PrintError(L.ERROR_PLAN)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
events:SetScript("OnEvent", function(_, _, item, success)
    if not IsSecret(item) and loading[item] then
        -- asked again at the next plan when it failed, a few times
        loading[item] = nil
        failed[item] = success == false and (failed[item] or 0) + 1 or nil
        loads = loads + 1
        ns.PlanChanged(true)
    end
end)

--------------------------------------------------------------------------------
-- /fpg plan
--------------------------------------------------------------------------------

local function Line(text, ...)
    ns.PrintLine(string_format(text, ...))
end

-- An item's link inside the white part of a line
local function Item(id)
    return ns.ItemText(id) .. COLOR.WHITE
end

-- What ns.StepLine and the other texts of Advice.lua and Stats.lua need besides the step, from a plan's info; name gives an item's name,
-- todo colors what is missing (ns.ToDo in the chat, nil in the frames)
function ns.LineContext(info, name, todo)
    local state = info.state
    return { play = state.play, rank = state.rank, rankTotals = state.rankTotals or ns.RANK_TOTALS,
        weekHours = info.weekHours, weekLeft = state.weekLeft, pace = info.pace, paceEstimate = info.paceEstimate,
        faction = state.faction, week = info.week, name = name, todo = todo }
end

local function Points(gain)
    return string_format("%.1f", gain)
end

-- "about 45 minutes", "about 12 hours"
function ns.HoursText(hours)
    if not hours then
        return L.PLAN_HOURS_UNKNOWN
    elseif hours < 1 then
        return string_format(L.PLAN_MINUTES, math_max(1, math_floor(hours * 60 + 0.5)))
    end
    return string_format(L.PLAN_HOURS, (string_format("%.1f", hours):gsub("%.0$", "")))
end

-- A price as text, "nothing" for none
local function AmountText(amount)
    local text = ns.PriceText(amount)
    return text ~= "" and text or L.PLAN_NOTHING
end

-- Why a step stands where it does, nil when its worth an hour is all there is to it (level: the rank held; todo:
-- as for ns.LineContext)
function ns.StepReason(step, level, todo)
    local parts = {}
    if step.why then
        parts[1] = L.PLAN_WHY[step.why]
    end
    for _, bonus in ipairs(step.bonuses) do
        parts[#parts + 1] = string_format(L.PLAN_BONUS, bonus.pieces)
    end
    if step.rank > level and step.wait ~= 0 then
        parts[#parts + 1] = string_format(L.PLAN_WAITS, (todo or ns.Plain)(string_format(L.TO_GO_RANK, step.rank)))
    end
    return #parts > 0 and table_concat(parts, ", ") or nil
end

-- The aim: its worth and price, then what to do for it now
local function PrintAim(plan, info, level)
    local aim = plan.aim
    ns.Print(L.PLAN_AIM, ns.ItemsText(aim, Item))
    Line(L.PLAN_WORTH, Points(aim.gain), AmountText(aim.price))
    local step, offers = ns.StepToDo(plan), {}
    Line("%s", ns.StepLine(step, ns.LineContext(info, Item, ns.ToDo)))
    -- while items load the plan does not know yet which marks it needs
    if info.loading == 0 then
        local char = ns.GetCharacter()
        offers = ns.MarkOffers(plan, ns.StatusOf(char, ns.GetDB()), char, ns.GetStore().rewards, ns.IsQuestDone)
    end
    local fastest = ns.FastestLine(info.state.play, step, offers)
    if fastest then
        Line("%s", fastest)
    end
    for _, offer in ipairs(offers) do
        Line("%s", ns.OfferText(offer, info.state.faction))
    end
    local reason = ns.StepReason(aim, level, ns.ToDo)
    if reason then
        Line(L.PLAN_REASON, reason)
    end
end

-- What the plan rests on: the weights, and what is not measured yet
local function PrintBasis(info)
    local weights = info.weights
    if weights.scale then
        Line(L.PLAN_PAWN, weights.text)
    else
        local text = string_format(weights.default and L.PLAN_PROFILE_DEFAULT or L.PLAN_PROFILE, weights.text)
        Line("%s", ns.WEIGHTS[weights.profile].estimate and text .. L.PLAN_PROFILE_ESTIMATE or text)
    end
    Line(L.PLAN_TIMES, (string_format("%.1f", info.weekHours):gsub("%.0$", "")))
    local names = {}
    for _, mark in ipairs(ns.MARKS) do
        if info.state.play[mark.battleground].estimate then
            names[#names + 1] = L.BATTLEGROUNDS[mark.battleground]
        end
    end
    if #names > 0 then
        Line(L.PLAN_ESTIMATED, ns.RATE_KNOWN, table_concat(names, ", "))
    end
    if info.paceEstimate then
        Line(L.PLAN_RANK_ESTIMATED)
    end
    if info.loading > 0 then
        Line(L.PLAN_LOADING, info.loading)
    end
end

-- What else is worth getting: the picks not bought with Honor, and the rewards that left the plan for one
local function PrintPicks(now)
    local shown = 0
    for _, entry in ipairs(now.picks) do
        if entry.state == "get" and shown < SHOWN_PICKS then
            if shown == 0 then
                Line("%s", L.PLAN_PICKS)
            end
            shown = shown + 1
            Line(L.PLAN_PICK, Points(entry.gain), ns.PickLine(entry, Item, ns.ToDo))
        end
    end
    for _, beaten in ipairs(now.beaten) do
        Line(L.PLAN_BEATEN, Item(beaten.id), ns.BetterText(beaten.pick, Item, ns.ToDo))
    end
end

function ns.PrintPlan()
    WhenLoaded(function(now, info)
        local char = ns.GetCharacter()
        local level = char.rank and char.rank.level or 0
        if not now.aim then
            ns.Print(L.PLAN_DONE)
            PrintPicks(now)
            PrintBasis(info)
            return
        end
        PrintAim(now, info, level)
        local first = now.steps[1].aim and 2 or 1
        local last = math_min(#now.steps, first + SHOWN_STEPS - 1)
        if last >= first then
            Line("%s", first == 2 and L.PLAN_AFTER or L.PLAN_ORDER)
        end
        for i = first, last do
            local step = now.steps[i]
            local reason = ns.StepReason(step, level, ns.ToDo)
            Line("%d. %s", i, string_format(L.PLAN_STEP, ns.ItemsText(step, Item), Points(step.gain), AmountText(step.price),
                step.at and string_format(L.PLAN_FROM_NOW, ns.HoursText(step.at)) or L.PLAN_HOURS_UNKNOWN) .. (reason and "; " .. reason or ""))
        end
        local total = now.total
        Line(L.PLAN_TOTAL, #now.steps, Points(total.gain), AmountText(total), ns.HoursText(total.hours))
        PrintPicks(now)
        PrintBasis(info)
    end)
end

--------------------------------------------------------------------------------
-- /fpg pin, unpin, skip, weights, trinket, picks
--------------------------------------------------------------------------------

-- The reward a typed text means, by its link, its ID or a part of its name that fits only one. Nothing and an error's
-- text otherwise. picks: a pick not bought with Honor is meant too
local function FindReward(text, char, picks)
    local rewards = {}
    for reward in pairs(ns.ITEMS) do
        rewards[reward] = ns.IsForClass(reward, char.class, char.faction) or nil
    end
    for _, pick in ipairs(picks and ns.PicksOf(char.class, char.faction) or {}) do
        rewards[pick] = true
    end
    local id = ns.LinkItem(text) or tonumber(text)
    if id then
        if rewards[id] then
            return id
        end
        return nil, L.ERROR_NO_REWARD
    end
    local found, count = nil, 0
    for reward in pairs(rewards) do
        local item = ns.KnownItem(reward)
        local name = item and item.name:lower() or ""
        if name == text then
            return reward
        elseif name:find(text, 1, true) then
            found, count = reward, count + 1
        end
    end
    if count > 1 then
        return nil, string_format(L.ERROR_REWARDS, count, text)
    end
    return found, L.ERROR_NO_REWARD
end

-- Call done(char, reward) with the reward a typed text means, or print why there is none
local function WithReward(text, done, picks)
    WhenLoaded(function()
        local char = ns.GetCharacter()
        local reward, why = FindReward(text, char, picks)
        if reward then
            done(char, reward)
        else
            ns.PrintError(why)
        end
    end)
end

-- A character's own choice changed: a new plan, and the settings page shows it
local function Refresh()
    ns.PlanChanged(true)
    ns.RefreshSettingsPanel()
end

-- Make a reward the aim until it is bought; nil: the plan chooses again
function ns.SetPin(reward)
    local char = ns.GetCharacter()
    if not char then
        return
    end
    char.pin = reward
    if reward and type(char.skip) == "table" then
        char.skip[reward], char.skip[ns.BLUE_OF[reward] or reward] = nil, nil
    end
    Refresh()
end

-- Leave a reward or a pick out of the plan (on) or take it back in. One left out is no aim, nor the epic piece made of it
function ns.SetSkipped(reward, on)
    local char = ns.GetCharacter()
    if not char then
        return
    end
    char.skip = type(char.skip) == "table" and char.skip or {}
    char.skip[reward] = on or nil
    if on and (char.pin == reward or (char.pin and ns.BLUE_OF[char.pin] == reward)) then
        char.pin = nil
    end
    Refresh()
end

-- What this character has pinned and skipped, for the settings page: { { id, pinned }, ... }, the pinned one first
function ns.PinsAndSkips()
    local char, list = ns.GetCharacter() or {}, {}
    for id in pairs(type(char.skip) == "table" and char.skip or {}) do
        list[#list + 1] = { id = id }
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    if char.pin then
        table.insert(list, 1, { id = char.pin, pinned = true })
    end
    return list
end

-- Unpin and take back everything skipped
function ns.ClearPinsAndSkips()
    local char = ns.GetCharacter()
    if char then
        char.pin, char.skip = nil, nil
        Refresh()
    end
end

-- /fpg pin <item>
function ns.PinReward(text)
    WithReward(text, function(char, reward)
        if ns.OwnedRewards(char)[reward] then
            ns.PrintError(string_format(L.ERROR_OWNED, ns.ItemText(reward) .. COLOR.ERROR))
            return
        end
        ns.SetPin(reward)
        ns.Print(L.PINNED, ns.ItemText(reward))
    end)
end

function ns.UnpinReward()
    local char = ns.GetCharacter()
    if not (char and char.pin) then
        ns.Print(L.PINNED_NONE)
        return
    end
    ns.Print(L.UNPINNED, ns.ItemText(char.pin))
    ns.SetPin(nil)
end

-- Leave a reward or a pick out of the plan, or take one left out back in; without a text the ones left out are listed
function ns.SkipReward(text)
    local char = ns.GetCharacter()
    if text == "" then
        local skipped = {}
        for reward in pairs(char and char.skip or {}) do
            skipped[#skipped + 1] = reward
        end
        table.sort(skipped)
        ns.Print(#skipped > 0 and L.SKIPPED_LIST or L.SKIPPED_NONE)
        for _, reward in ipairs(skipped) do
            Line("%s", Item(reward))
        end
        return
    end
    WithReward(text, function(own, reward)
        ns.SetSkipped(reward, not (type(own.skip) == "table" and own.skip[reward]))
        ns.Print(own.skip[reward] and L.SKIPPED or L.UNSKIPPED, ns.ItemText(reward))
    end, true)
end

-- Let an entry of ns.WeightsList value this character's items; nil: the default again
function ns.SetWeights(weights)
    local char = ns.GetCharacter()
    if char then
        char.weights = weights and { scale = weights.scale, profile = weights.profile } or nil
        Refresh()
    end
end

-- Choose what values the items, by its number in the list or its name; without a text the list is printed
function ns.ChooseWeights(text)
    local char = ns.GetCharacter()
    if not char then
        ns.PrintError(L.ERROR_PLAN)
        return
    end
    local all, now = AllWeights(), Weights(char)
    if text == "" then
        ns.Print(L.WEIGHTS_HEADER, now.text)
        for i, weights in ipairs(all) do
            Line("%d. %s", i, string_format(weights.scale and L.WEIGHTS_PAWN or L.WEIGHTS_BUILT_IN, weights.text))
        end
        return
    end
    local chosen = all[tonumber(text) or 0]
    for _, weights in ipairs(all) do
        chosen = chosen or (weights.text:lower() == text and weights) or nil
    end
    if not chosen then
        ns.PrintError(string_format(L.ERROR_WEIGHTS, text))
        return
    end
    ns.SetWeights(chosen)
    ns.Print(L.WEIGHTS_SET, chosen.text)
end

-- /fpg trinket: whether the PvP trinket comes before everything else
function ns.ToggleTrinketFirst()
    ns.SetOption("trinketFirst", not ns.GetDB().trinketFirst)
    ns.Print(L.TRINKET_FIRST, ns.GetDB().trinketFirst and L.ON or L.OFF)
end

-- /fpg picks: whether the picks not bought with Honor compete in the plan
function ns.ToggleIncludePicks()
    ns.SetOption("includePicks", not ns.GetDB().includePicks)
    ns.Print(L.INCLUDE_PICKS, ns.GetDB().includePicks and L.ON or L.OFF)
end

--------------------------------------------------------------------------------
-- /fpg enchants (FRV-684)
--------------------------------------------------------------------------------

-- The best enchants of a slot typed by its name; without one, or with one that takes none, the slots are listed
function ns.PrintEnchants(text)
    local slot
    local names = {}
    for i, name in ipairs(ns.ENCHANT_SLOTS) do
        names[i] = name
        if text == name or text == L.SLOTS[name]:lower() then
            slot = name
        end
    end
    local list = table_concat(names, ", ")
    if not slot then
        if text == "" then
            ns.Print(L.ENCHANT_SLOTS, list)
        else
            ns.PrintError(string_format(L.ERROR_ENCHANT_SLOT, text, list))
        end
        return
    end
    local by, weights = ns.EnchantBasis()
    if not by then
        ns.PrintError(L.ERROR_ENCHANTS)
        return
    end
    local shown, unknown = 0, {}
    ns.Print(L.ENCHANTS_HEADER, L.SLOTS[slot])
    for _, entry in ipairs(ns.RankEnchants(slot, by, nil, ns.EnchantFilter())) do
        local enchant = ns.ENCHANTS[entry.spell]
        if not entry.value then
            unknown[#unknown + 1] = enchant.name
        elseif shown < ns.TOP_ENCHANTS then
            shown = shown + 1
            Line(L.ENCHANT_LINE, shown, enchant.name, enchant.text, Points(entry.value), ns.EnchantSource(entry.spell))
        end
    end
    if shown == 0 then
        Line(ns.NoEnchantText(slot, by, nil, ns.GetDB().onlyMyEnchants))
    end
    if #unknown > 0 then
        Line(L.ENCHANTS_UNKNOWN, table_concat(unknown, ", "))
    end
    Line(weights.scale and L.PLAN_PAWN or L.PLAN_PROFILE, weights.text)
end

--------------------------------------------------------------------------------
-- /fpg debug
--------------------------------------------------------------------------------

-- What the plan is made of now, as lines of plain text
function ns.PlanDebugLines()
    local now, info = ns.GetPlan(true)
    if not now then
        return { "plan: the game does not tell your class and faction now" }
    end
    local weights, known = info.weights, 0
    for _ in pairs(KnownValues(weights)) do
        known = known + 1
    end
    local lines = {
        string_format("plan: %d steps, battlegrounds with games of their own: %d, values by %s %s, %d items valued, %d "
            .. "still loading", #now.steps, info.state.play.own, weights.scale and "Pawn's scale" or "the built-in profile",
            weights.text, known, info.loading),
        string_format("plan's pace: %s Rank Points a week%s, %.1f hours of battlegrounds a week",
            info.pace and ns.Thousands(info.pace) or "the cap's", info.paceEstimate and " (estimate)" or "",
            info.weekHours),
        string_format("picks not bought with Honor: %d listed, %d still loading, %d rewards left the plan for one",
            #now.picks, info.pending, #now.beaten)
    }
    if info.took then
        lines[#lines + 1] = string_format("plan made in %.1f ms", info.took)
    end
    return lines
end

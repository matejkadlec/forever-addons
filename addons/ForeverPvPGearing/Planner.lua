local _, ns = ...

-- The plan in the game (FRV-680): it gathers what Plan.lua works with (what the items are worth, by the Pawn AddOn's
-- scale or the built-in weights, the character and its rates), makes the plan again when something changed, and has
-- /fpg plan, pin, unpin, skip, weights and trinket. Pawn's functions are looked up when they are called, each in
-- pcall: the AddOn works without Pawn.

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret

local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local print = print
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
-- /fpg plan shows this many steps after the aim
local SHOWN_STEPS = 5
-- What the game has not loaded yet is asked for this often, then the plan goes without it
local LOAD_TRIES, LOAD_WAIT = 10, 0.5
local WEEK = 7 * 24 * 3600

-- [worn slot] = its name in Data/Items.lua; the hands go by the item (HAND_SLOTS)
local WORN_SLOTS = { "head", "neck", "shoulder", nil, "chest", "waist", "legs", "feet", "wrist", "hands", "finger",
    "finger", "trinket", "trinket", "back" }
WORN_SLOTS[18] = "ranged"
local HAND_SLOTS = { INVTYPE_2HWEAPON = "twohand", INVTYPE_WEAPON = "onehand", INVTYPE_WEAPONMAINHAND = "mainhand",
    INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_SHIELD = "shield", INVTYPE_HOLDABLE = "held" }
-- [a set bonus's stat] = Pawn's name for it
local PAWN_STATS = { ITEM_MOD_AGILITY_SHORT = "Agility", ITEM_MOD_STAMINA_SHORT = "Stamina",
    ITEM_MOD_ATTACK_POWER_SHORT = "Ap", ITEM_MOD_SPELL_POWER_SHORT = "SpellPower",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SpellDamage", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "Healing" }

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

-- The values known, by link or reward, of the weights they were made with
local values, valuesOf = {}, nil
-- [item] = true: asked of the game, not there yet
local loading = {}

-- What an item is worth (a reward's ID or a link, its enchant not counted), nil while the game has not loaded it
local function ValueOf(item, weights, ranged)
    if values[item] then
        return values[item]
    end
    local id, link = type(item) == "number" and item or ns.LinkItem(item), item
    if not id then
        return nil
    end
    local ok, _, full = pcall(C_Item and C_Item.GetItemInfo, item)
    if not ok or IsSecret(full) or type(full) ~= "string" then
        if not loading[id] then
            loading[id] = true
            ns.Ask(C_Item and C_Item.RequestLoadItemDataByID, id)
        end
        return nil
    elseif link == id then
        link = full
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

-- What stats are worth, for the set bonuses
local function StatsWorth(stats, weights)
    if weights.profile then
        return ns.StatsValue(stats, ns.WEIGHTS[weights.profile].stats)
    end
    local named, split = {}, {}
    for stat, amount in pairs(stats) do
        local name = PAWN_STATS[stat]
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
    local function Worth(list)
        return tonumber((Pawn("PawnGetItemValue", list, nil, nil, weights.scale, false, false, true))) or 0
    end
    return math_max(Worth(named), Worth(split))
end

-- The set bonuses' worth ({ [spell] = worth }) for a class, and how the points of these weights compare with those of
-- the class's built-in profile (Pawn's can be on any scale), for what has a flat worth
local function BonusWorth(weights, class, faction)
    local worth, ours, theirs, flat = {}, 0, 0, {}
    local profile = { profile = weights.profile or ns.CLASS_WEIGHTS[class] }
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

--------------------------------------------------------------------------------
-- The plan of this character
--------------------------------------------------------------------------------

-- What is worn, each with its slot and value; nil for one still loading
local function WornValues(char, weights)
    local worn = {}
    for slot, link in pairs(char.worn or {}) do
        local item = ns.LinkItem(link)
        local name = WORN_SLOTS[slot]
        if not name and item then
            local ok, _, _, _, place = pcall(C_Item and C_Item.GetItemInfoInstant, item)
            name = ok and not IsSecret(place) and HAND_SLOTS[place or ""]
        end
        if name and item then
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
            valuesOf = nil
            ns.PlanChanged()
        end)
    end
end

-- The state ns.MakePlan needs, nil while the game does not tell the class and faction. Also info = { weights, loading =
-- the items without a value yet, rates, paceEstimate, pace, weekHours }
local function State(char)
    if not (char.class and char.faction) then
        return nil
    end
    HookPawn()
    local weights = Weights(char)
    local key = weights.scale and "scale " .. weights.scale or weights.profile
    if key ~= valuesOf then
        values, valuesOf = {}, key
    end
    local games, now = ns.Games(), ns.Now()
    local rates = ns.AllRates(games)
    local info = { weights = weights, rates = rates, loading = 0, weekHours = (ns.WeekHours(games, now)) }
    local pace, weeks = ns.CharacterPace(char)
    info.pace, info.paceEstimate = ns.PlanPace(rates, char.rank, info.weekHours, pace, weeks)
    local owned, held, reading = ns.OwnedRewards(char), ns.HeldItems(char), ns.GameReading(char)
    if char.pin and owned[char.pin] then
        char.pin = nil
    end
    local state = { class = char.class, faction = char.faction, values = {}, owned = owned, seals = {},
        honor = reading.honor, honorCap = reading.honorCap, marks = reading.marks, pace = info.pace,
        weekHours = info.weekHours, weekLeft = 1, play = ns.PlayRates(rates), prices = ns.GetStore().prices,
        trinketFirst = ns.GetDB().trinketFirst, pin = char.pin, skip = char.skip,
        dual = ns.Ask(CanDualWield) == true }
    for id, item in pairs(ns.ITEMS) do
        if ns.IsForClass(id, char.class, char.faction) then
            local value = ValueOf(id, weights, item.slot == "ranged")
            info.loading = info.loading + (value and 0 or 1)
            -- the PvP trinket's stats do not count, it is only asked for: the plan names it
            if not item.essential then
                state.values[id] = value
            end
        end
    end
    state.worn = WornValues(char, weights)
    for _, worn in ipairs(state.worn) do
        info.loading = info.loading + (worn.value and 0 or 1)
    end
    for slot, seal in pairs(ns.SEALS) do
        state.seals[slot] = (held[seal.item] or 0) > 0 or nil
    end
    local factor
    state.bonus, factor = BonusWorth(weights, char.class, char.faction)
    state.trinketValue = ns.TRINKET_VALUE * factor
    local rank, weekEnd = char.rank, ns.WeekEnd()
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
    return state, info
end

local plan, planInfo, made
local changed = true

-- Something the plan is made of changed: the next one asking for it gets a new one
function ns.PlanChanged()
    changed = true
end

-- This character's plan (ns.MakePlan) and its info (State); nil while the game does not tell the class and faction.
-- It is made again after a change, at most once a second unless now is true
function ns.GetPlan(now)
    local char, time = ns.GetCharacter(), ns.Now()
    if not char then
        return nil
    end
    if made and not now and (time == made or (not changed and time - made < OLD)) then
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

-- Call done(plan, info) when every item's value is there, or after some seconds without the rest
local function WhenLoaded(done, tries)
    ns.ReadCharacter()
    local now, info = ns.GetPlan(true)
    if info and info.loading > 0 and (tries or 1) < LOAD_TRIES then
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
events:SetScript("OnEvent", function(_, _, item)
    if not IsSecret(item) and loading[item] then
        -- asked again at the next plan when it failed
        loading[item] = nil
        ns.PlanChanged()
    end
end)

--------------------------------------------------------------------------------
-- /fpg plan
--------------------------------------------------------------------------------

local function Line(text, ...)
    print(string_format("  %s%s|r", COLOR.YELLOW, string_format(text, ...)))
end

-- An item's link inside a yellow line
local function Item(id)
    return ns.ItemText(id) .. COLOR.YELLOW
end

-- "[boots] + [gauntlets]", an epic armor piece with its seal
local function ItemsText(step)
    local parts = {}
    for _, id in ipairs(step.items) do
        parts[#parts + 1] = ns.BLUE_OF[id] and string_format(L.PLAN_SEAL, Item(id)) or Item(id)
    end
    return table_concat(parts, " + ")
end

local function Points(gain)
    return string_format("%.1f", gain)
end

-- "about 45 minutes", "about 12 hours"
local function Hours(hours)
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

-- Why a step stands where it does, nil when its worth an hour is all there is to it
local function Reason(step, level)
    local parts = {}
    if step.why then
        parts[1] = L.PLAN_WHY[step.why]
    end
    for _, bonus in ipairs(step.bonuses) do
        parts[#parts + 1] = string_format(L.PLAN_BONUS, bonus.pieces)
    end
    if step.rank > level and step.wait ~= 0 then
        parts[#parts + 1] = string_format(L.PLAN_WAITS, step.rank)
    end
    return #parts > 0 and table_concat(parts, ", ") or nil
end

-- The aim: its worth and price, then what is missing now
local function PrintAim(aim, level)
    ns.Print(L.PLAN_AIM, ItemsText(aim))
    Line(L.PLAN_WORTH, Points(aim.gain), AmountText(aim.price))
    if aim.now then
        Line(L.PLAN_NOW)
    else
        if aim.missing.honor > 0 or next(aim.missing.marks) then
            Line(L.PLAN_MISSING, AmountText(aim.missing))
        end
        if aim.rank > level then
            Line(L.PLAN_RANK, aim.rank, level, aim.wait and Hours(aim.wait) or L.PLAN_RANK_NEVER)
        end
        Line(L.PLAN_TIME, Hours(aim.hours))
    end
    local reason = Reason(aim, level)
    if reason then
        Line(L.PLAN_REASON, reason)
    end
end

-- What the plan rests on: the weights, and what is not measured yet
local function PrintBasis(info, known)
    local weights = info.weights
    if weights.scale then
        Line(L.PLAN_PAWN, weights.text)
    else
        local text = string_format(weights.default and L.PLAN_PROFILE_DEFAULT or L.PLAN_PROFILE, weights.text)
        Line("%s", ns.WEIGHTS[weights.profile].estimate and text .. L.PLAN_PROFILE_ESTIMATE or text)
    end
    if not known then
        Line(L.PLAN_NO_RATES, ns.RATE_KNOWN)
    else
        Line(L.PLAN_TIMES, (string_format("%.1f", info.weekHours):gsub("%.0$", "")))
        local names = {}
        for _, mark in ipairs(ns.MARKS) do
            if not info.rates[mark.battleground].known then
                names[#names + 1] = L.BATTLEGROUNDS[mark.battleground]
            end
        end
        if #names > 0 then
            Line(L.PLAN_ESTIMATED, table_concat(names, ", "))
        end
    end
    if info.paceEstimate then
        Line(L.PLAN_RANK_ESTIMATED)
    end
    if info.loading > 0 then
        Line(L.PLAN_LOADING, info.loading)
    end
end

function ns.PrintPlan()
    WhenLoaded(function(now, info)
        local char = ns.GetCharacter()
        local level = char.rank and char.rank.level or 0
        if not now.aim then
            ns.Print(L.PLAN_DONE)
            PrintBasis(info, now.known)
            return
        end
        PrintAim(now.aim, level)
        local first = now.steps[1].aim and 2 or 1
        local last = math_min(#now.steps, first + SHOWN_STEPS - 1)
        if last >= first then
            Line("%s", first == 2 and L.PLAN_AFTER or L.PLAN_ORDER)
        end
        for i = first, last do
            local step = now.steps[i]
            local reason = Reason(step, level)
            Line("%d. %s", i, string_format(L.PLAN_STEP, ItemsText(step), Points(step.gain), AmountText(step.price),
                step.at and string_format(L.PLAN_FROM_NOW, Hours(step.at)) or L.PLAN_HOURS_UNKNOWN) .. (reason and "; " .. reason or ""))
        end
        local total = now.total
        Line(L.PLAN_TOTAL, #now.steps, Points(total.gain), AmountText(total), Hours(total.hours))
        PrintBasis(info, now.known)
    end)
end

--------------------------------------------------------------------------------
-- /fpg pin, unpin, skip, weights, trinket
--------------------------------------------------------------------------------

-- The reward a typed text means, by its link, its ID or a part of its name that fits only one. Nothing and an error's
-- text otherwise
local function FindReward(text, char)
    local id = ns.LinkItem(text) or tonumber(text)
    if id then
        if ns.IsForClass(id, char.class, char.faction) then
            return id
        end
        return nil, L.ERROR_NO_REWARD
    end
    local found, count = nil, 0
    for reward in pairs(ns.ITEMS) do
        if ns.IsForClass(reward, char.class, char.faction) then
            local name = ns.Ask(C_Item and C_Item.GetItemInfo, reward)
            name = type(name) == "string" and name:lower() or ""
            if name == text then
                return reward
            elseif name:find(text, 1, true) then
                found, count = reward, count + 1
            end
        end
    end
    if count > 1 then
        return nil, string_format(L.ERROR_REWARDS, count, text)
    end
    return found, L.ERROR_NO_REWARD
end

-- Call done(char, reward) with the reward a typed text means, or print why there is none
local function WithReward(text, done)
    WhenLoaded(function()
        local char = ns.GetCharacter()
        local reward, why = FindReward(text, char)
        if reward then
            done(char, reward)
            ns.PlanChanged()
        else
            ns.PrintError(why)
        end
    end)
end

-- Make a reward the aim until it is bought
function ns.PinReward(text)
    WithReward(text, function(char, reward)
        if ns.OwnedRewards(char)[reward] then
            ns.PrintError(string_format(L.ERROR_OWNED, ns.ItemText(reward) .. COLOR.RED))
            return
        end
        char.pin = reward
        if char.skip then
            char.skip[reward], char.skip[ns.BLUE_OF[reward] or reward] = nil, nil
        end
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
    char.pin = nil
    ns.PlanChanged()
end

-- Leave a reward out of the plan, or take one left out back in; without a text the ones left out are listed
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
        own.skip = type(own.skip) == "table" and own.skip or {}
        own.skip[reward] = not own.skip[reward] or nil
        if own.skip[reward] and (own.pin == reward or (own.pin and ns.BLUE_OF[own.pin] == reward)) then
            own.pin = nil
        end
        ns.Print(own.skip[reward] and L.SKIPPED or L.UNSKIPPED, ns.ItemText(reward))
    end)
end

-- The settings page shows what a command changed
local function Refresh()
    ns.PlanChanged()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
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

-- Whether the PvP trinket comes before everything else
function ns.SetTrinketFirst(on)
    ns.GetDB().trinketFirst = on
    Refresh()
end

function ns.ToggleTrinketFirst()
    ns.SetTrinketFirst(not ns.GetDB().trinketFirst)
    ns.Print(L.TRINKET_FIRST, ns.GetDB().trinketFirst and L.ON or L.OFF)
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
    for _ in pairs(values) do
        known = known + 1
    end
    local lines = {
        string_format("plan: %d steps, hours %s, values by %s %s, %d items valued, %d still loading", #now.steps,
            now.known and "known" or "not known", weights.scale and "Pawn's scale" or "the built-in profile",
            weights.text, known, info.loading),
        string_format("plan's pace: %s Rank Points a week%s, %.1f hours of battlegrounds a week",
            info.pace and ns.Thousands(info.pace) or "the cap's", info.paceEstimate and " (estimate)" or "",
            info.weekHours)
    }
    if info.took then
        lines[#lines + 1] = string_format("plan made in %.1f ms", info.took)
    end
    return lines
end

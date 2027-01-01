local _, FM = ...

-- What other AddOns may use (FRV-1247; Forever Enhanced Mailbox collects the items of a pick from the mail with it): the global
-- ForeverFreeMarketAPI. It only reads the plan as it stands, never starts a pass or a plan, prints nothing and returns copies.
-- version goes up when a function is added or changes; one that is here keeps its meaning.
--   IsEnabled(): whether the marketplace is on
--   HasPicks(): whether there is a plan with picks, the one shown or, after a login, the one saved at logout (cheap, for a button's
--     state); without one also whether the AH was scanned at all
--   GetPickNeeds(): this character's picks in the order of the Picks tab, those of the plan, then accepted ones that wait, without
--     completed and hidden ones: { { rank (its number there), itemID, name, quality (nil while not known), amount (what it still
--     makes or sells), needs = { { itemID, key, name, count, shared }, ... } }, ... }. needs: the units it still takes that are not
--     in your bags: its materials, those of materials it crafts itself, its crafting station with the materials of that, a tool, a
--     pattern to learn; of a flip the units to sell. What lies in your bags goes to the picks before it first, so the
--     counts of all picks add up, those of a shared one aside: one unit serves every pick that names it. An empty needs: it has all
--   ItemKey(itemID, link): the key needs go by: the item ID as text, with the bonus IDs behind it ("4234:1700") for an item
--     whose "of the ..." variants differ, which no plain need takes; nil while the link's item is not loaded

local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local tonumber = tonumber
local tostring = tostring
local type = type

local EMPTY = {}
local SELLS = { flip = true, vendor = true, stock = true }

local function Int(n)
    n = tonumber(n)
    return n and n > 0 and math_floor(n + 1e-9) or 0
end

local function InBags(key)
    local _, _, _, bags = FM.Owned(key)
    return Int(bags)
end

-- The units a flip, a vendor flip or a Stock pick still has to list
local function ToList(pick)
    local units = math_max(0, Int(pick.listUnits) - Int(FM.KeptUnits(pick)))
    local since = tonumber(pick.planAt) or tonumber(pick.goalFrom) or tonumber(pick.frozenAt)
    return math_max(0, units - (since and Int(FM.PostedSince(pick.key, since, pick.char)) or 0))
end

-- What a pick takes that is or may still come to you: { { key, n, shared }, ... }, one entry per item, and what it still makes or
-- sells. What it crafts itself and what another pick still makes for it is no mail's
local function Wants(pick)
    local list, at = {}, {}
    local function Add(key, n, shared)
        if n <= 0 or not key then return end
        local e = at[key]
        if not e then
            e = { key = key, n = 0, shared = shared }
            at[key], list[#list + 1] = e, e
        end
        e.n = shared and math_max(e.n, n) or e.n + n
    end
    if SELLS[pick.kind] then
        local units = ToList(pick)
        Add(pick.key, units)
        return list, units
    end
    local now = FM.PickMaterials(pick)
    if not now then return list, 0 end
    for _, line in ipairs(now.lines) do Add(line.key, line.need - line.craft - line.linked) end
    for _, e in ipairs(FM.PickStationList(pick)) do
        if e.own and not e.stands then Add(e.s.key, 1, true) end
        for _, m in ipairs(FM.StationMats(pick, e.s) or EMPTY) do
            if not m.craft then Add(m.key, m.need) end
        end
    end
    for _, name in ipairs(FM.PickTools(pick)) do
        local where, key = FM.PickToolAt(pick, name)
        if where == "mail" then Add(key, 1, true) end
    end
    if pick.kind == "learn" and FM.PickGoal(pick) == 0 then
        local craft = FM.KnownCraft(pick.key)
        Add(craft and FM.PatternHeld(craft) or nil, 1, true)
    end
    return list, Int(now.left)
end

-- Whether a pick is one of this character's that the Picks tab lists and that is not done: of those out of scope only one you
-- accepted, which waits there (FRV-1215). A flip that bought all its units still has them to list
local function Counts(pick)
    return not pick.hiddenNow and (not pick.extra or pick.waits) and (not pick.char or pick.char == FM.PlayerName())
        and (SELLS[pick.kind] or not FM.PickDone(pick)) and true or false
end

local function Picks()
    return type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY
end

-- This character's plan saved at logout while this session has shown none (trade/PickState.lua), nil without one that counts
local function SavedPicks()
    local r = FM.R()
    local saved = type(r.savedPlans) == "table" and r.savedPlans[FM.PlayerName()]
    local plan = type(saved) == "table" and saved.v == FM.GetVersion() and type(r.last) == "table" and saved.plan
    return type(plan) == "table" and type(plan.picks) == "table" and plan.picks[1] and plan.picks or nil
end

local API = { version = 1 }

function API.IsEnabled()
    return FM.MarketEnabled() and true or false
end

function API.HasPicks()
    local last = FM.R().last
    return Picks()[1] ~= nil or SavedPicks() ~= nil, type(last) == "table" and last.t ~= nil
end

-- What GetPickNeeds tells of the plan that stands in FM.trade
local function Needs()
    -- (what a craft takes is known from the recipes alone: they are read when no pass did yet)
    if Picks()[1] then FM.Sources() end
    local list, taken = {}, {}
    for i, pick in ipairs(Picks()) do
        if Counts(pick) then
            local wants, amount = Wants(pick)
            local needs = {}
            for _, want in ipairs(wants) do
                local before = taken[want.key] or 0
                local count = want.n
                if want.shared then
                    count = math_max(0, count - InBags(want.key))
                else
                    count = math_max(0, count - math_max(0, InBags(want.key) - before))
                    taken[want.key] = before + want.n
                end
                if count > 0 then
                    needs[#needs + 1] = { itemID = FM.ItemIDFromKey(want.key), key = want.key, name = tostring(FM.GetName(want.key)),
                        count = count, shared = want.shared }
                end
            end
            if amount > 0 then
                list[#list + 1] = { rank = pick.rank or i, itemID = FM.ItemIDFromKey(pick.key), name = tostring(FM.GetName(pick.key)),
                    quality = FM.ItemQuality(pick.key), amount = amount, needs = needs }
            end
        end
    end
    return list
end

function API.GetPickNeeds()
    if Picks()[1] or not SavedPicks() then return Needs() end
    -- after a login: the saved plan stands there for this question alone, then what was there before. So a pass that runs, and the
    -- one after login that looks whether there are numbers yet, go on as if nobody had asked
    local shown = FM.trade
    local ok, list = pcall(function()
        FM.ShowSavedPlan()
        return Needs()
    end)
    FM.trade = shown
    if not ok then error(list, 0) end
    return list
end

function API.ItemKey(itemID, link)
    local key = tostring(itemID)
    if not FM.IsVariant(key, link) then return key end
    local bonus = FM.LinkBonus(link)
    return bonus and (bonus ~= "" and key .. ":" .. bonus or key)
end

ForeverFreeMarketAPI = API

-- ForeverFreeMarket: a play session with Auto-refresh on and its triggers as they come (FRV-771), read by light passes
-- (FRV-768) and counted by /ffm perf (FRV-772). What a trigger's pass costs is checked by counts, never by milliseconds.
-- Rules:
--   * no pass of the session computes a row (a step before the plan's)
--   * a light pass judges no candidate but the picks shown and the rows whose units moved: their own, or those of a
--     material (FRV-769)
--   * at most NEW_PLANS of its events end in a new plan: a row that has become worth a place, gold for another pick
--   * after it /ffm perf has the three kinds of pass counted, and still names the whole pass from before the session
-- What each event does to the plan: lightplan_test.lua

local H = require("harness")
local M = require("passmarket")
local W = require("holdings")

local NEW_PLANS = 2

-- The market with its first plan, every trigger ticked but the login and your auctions (the defaults of 1.213 to 1.235)
local function Load()
    local w = W.Load()
    local settings = w.FM.GetSettings()
    H.eq(w.FM.AutoRefresh(), true, "Auto-refresh on")
    for _, trigger in ipairs(w.FM.AUTO_TRIGGERS) do settings[trigger.key] = trigger.id ~= "login" and trigger.id ~= "auctions" end
    return w
end

-- What is still to buy of a pick's materials (share of it), bought for the cheapest price
local function BuyFor(w, key, share)
    local FM, bought = w.FM, 0
    for _, pick in ipairs(FM.trade.picks) do
        if pick.key == key then
            for _, b in ipairs(FM.PickBuysLeft(pick)) do
                local n = math.floor(b.ah * share)
                if n > 0 then W.Buy(w, b.key, n, FM.FpView(FM.R().last).Get(b.key).ladder[1][1]) end
                bought = bought + n
            end
        end
    end
    H.eq(bought > 0, true, "something to buy for " .. key)
end

local function Craft(w, key, runs) H.eq(W.Craft(w, key, runs), runs, runs .. " crafted of " .. key) end

local function Gold(w, n)
    w.gold = w.gold + n
    w.env.FireEvent("PLAYER_MONEY")
    W.Settle(w)
end

-- An evening: { what, fn(w) }
local SESSION = {
    { "a pick's materials bought", function(w) BuyFor(w, M.BELT, 1) end },
    { "the mailbox opened", function(w) W.Mailbox(w) end },
    { "its mail taken", function(w) W.TakeMail(w) end },
    { "half of it crafted", function(w) Craft(w, M.BELT, 20) end },
    { "the rest crafted", function(w) Craft(w, M.BELT, 20) end },
    { "a material looted", function(w) W.Loot(w, M.LEATHER, 5) end },
    { "a part of another pick's materials bought", function(w) BuyFor(w, M.VEST, 0.5) end },
    { "units sent by another character", function(w) W.Mailbox(w, { id = tonumber(M.LEATHER), n = 10, sender = "Bankalt", subject = "for you" }) end },
    { "all of it taken", function(w) W.TakeMail(w) end },
    { "a sale's gold in the mailbox", function(w) W.Mailbox(w, { money = 9000, subject = "Auction successful" }) end },
    { "taken too", function(w) W.TakeMail(w) end },
    { "a repair", function(w) Gold(w, -20000) end },
    { "a quest reward", function(w) Gold(w, 30000) end },
    { "something else looted", function(w) W.Loot(w, M.SPICE, 3) end },
    { "an item without a price looted", function(w) W.Loot(w, "999999", 1) end },
    { "a stack of cloth looted", function(w) W.Loot(w, M.CLOTH, 5) end },
    { "100 gold from another character", function(w) Gold(w, 1000000) end },
}

-- Your units of every item, wherever they are
local function Units(w)
    local units = {}
    for id, n in pairs(w.bags) do units[tostring(id)] = tostring(n) end
    for at, list in pairs({ mail = w.mails, way = w.coming }) do
        for _, m in ipairs(list) do
            if m.id then units[tostring(m.id)] = (units[tostring(m.id)] or "0") .. " " .. at .. m.n end
        end
    end
    return units
end

-- Every light pass that ends from now on: the candidates it judged and the picks shown then, { judged = , picks = } each
local function Watch(FM)
    local passes, judged = {}, {}
    local Count, Done = FM.TimingCount, FM.TimingDone
    FM.TimingCount = function(run, name, n)
        if name == "evals" then -- (Evaluate of trade/picks/Pass.lua says it, its candidate its first local)
            local what, c = debug.getlocal(2, 1)
            H.eq(what, "c", "the candidate judged")
            judged[run] = judged[run] or {}
            judged[run][c.row.key] = true
        end
        return Count(run, name, n)
    end
    FM.TimingDone = function(run, flags)
        if run and not run.done and flags and flags:find("l", 1, true) then
            local picks = {}
            for _, p in ipairs(FM.trade.picks) do picks[p.key] = true end
            passes[#passes + 1] = { judged = judged[run] or {}, picks = picks }
        end
        return Done(run, flags)
    end
    return passes
end

H.test("a session: no trigger computes a row, light passes judge the plan's items, few events make a new plan (FRV-772)", function()
    local w = Load()
    local FM = w.FM
    local first -- the plan's first step of a pass, those before it compute the rows
    for step, name in ipairs(FM.TIMING_STEPS) do
        if name == "Your set picks' rows" then first = step end
    end
    local light, seen, new = Watch(FM), #FM.TimingRecords(), {}
    H.same({ seen, FM.TimingLast("pass").why }, { 1, "refresh" }, "everything computed once, before the session")
    for _, event in ipairs(SESSION) do
        local what, before, from = event[1], Units(w), #light
        event[2](w)
        local after, moved = Units(w), {}
        for _, units in ipairs({ before, after }) do
            for key in pairs(units) do moved[key] = before[key] ~= after[key] end
        end
        -- a row whose own units moved, or those of a material
        local function Moved(key)
            local craft = FM.Sources().byKey[key]
            for _, g in ipairs(craft and craft.reagents or {}) do
                if moved[g.key] then return true end
            end
            return moved[key] == true
        end
        for i = from + 1, #light do
            for key in pairs(light[i].judged) do
                H.eq(light[i].picks[key] or Moved(key), true, what .. ": a light pass judged " .. key .. ", outside the plan")
            end
        end
        local records, planned = FM.TimingRecords(), false
        for i = seen + 1, #records do
            for _, step in ipairs(records[i].steps) do
                H.eq(step[1] >= first, true, what .. ": no row step, " .. FM.TIMING_STEPS[step[1]])
            end
            planned = planned or not records[i].flags:find("l", 1, true)
        end
        if planned then new[#new + 1] = what end
        seen = #records
    end
    H.eq(#light, #SESSION - 1, "a light pass for every event, but the item the marketplace doesn't count")
    H.eq(#new <= NEW_PLANS, true, #new .. " events made a new plan: " .. table.concat(new, ", "))

    -- /ffm perf after it: how many of each kind and trigger, without their times
    local lines, counts, whole = FM.TimingLines(), {}, false
    for i, line in ipairs(lines) do
        whole = whole or line:find("And the last ones before them that computed everything:", 1, true)
            and lines[i + 1]:find("Refresh: a new Picks plan", 1, true) ~= nil
        local text = line:match("^  (.+times?), [%d%.]+ ms of work %(most [%d%.]+%), done in %d+%.%d%d s %(most %d+%.%d%d%), longest frame [%d%.]+ ms$")
        if text then counts[#counts + 1] = text end
    end
    H.eq(whole, true, "the whole pass of before the session is still listed")
    H.same(counts, { "Light pass, Bags and bank: 6 times", "Light pass, Mailbox opened or mail collected: 6 times", "Light pass, Crafts: 2 times",
        "Light pass, Purchases: 2 times", "New plan on the rows shown, Bags and bank: 2 times", "Everything computed, Refresh: 1 time" },
        "the three kinds, counted by trigger")
    H.eq(lines[#lines], "  Of 16 light passes 2 became a new plan (there is room for another pick: 1; something new to sell or make: 1)",
        "and why light ones became a new plan")
end)

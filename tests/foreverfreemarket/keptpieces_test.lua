-- ForeverFreeMarket core/Store.lua (FM.kept, FM.LogLines), trade/Listings.lua, trade/Picks.lua: what a plan reads that did
-- not change is kept from the plan before (FRV-770).
-- Rules:
--   * every plan and every light pass gives the same with the kept pieces as without them, whatever happened between:
--     purchases, crafts, mail, loot, posts, sales, cancels, a look at your auctions, a filter, hours
--   * a log is read again once a line came, went or was written again in its place
--   * a light pass after an event that touches no auction of yours reads no auction log and makes no candidate but those
--     of the plan's items; a pick out of scope is judged again only when an item it reads or its gold changed

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")
local W = require("holdings")
local B = F.Base36

-- Nothing is kept from here on: each plan makes every piece
local function Forget(FM)
    FM.kept = setmetatable({}, { __newindex = function() end })
    local judge = FM.PicksJudge
    FM.PicksJudge = function(c)
        if c.kept then c.kept.looks = {} end
        return judge(c)
    end
end

local function Minute(w) return math.floor((w.env.clock - w.FM.EPOCH) / 60) end

-- Your character's auction list as the AH gives it: w.auctions = { { aid, key, n, buyout (of the auction), sold }, ... }
local function Look(w)
    local r, list = w.FM.R(), {}
    for _, a in ipairs(w.auctions) do
        list[#list + 1] = table.concat({ a.aid, a.key, B(a.n), B(a.buyout), a.sold and "s" or "a", "3" }, ":")
    end
    r.owned.Tester = { t = w.env.clock, list = table.concat(list, ","), v = 2 }
    w.FM.listingsVersion = (w.FM.listingsVersion or 0) + 1
end

local function Event(w, kind, a, n)
    local r = w.FM.R()
    r.events[#r.events + 1] = table.concat({ B(Minute(w)), "Tester", kind, a.key, B(n or a.n), B(a.buyout), a.aid, B(Minute(w) - 1) }, ",")
    w.FM.listingsVersion = (w.FM.listingsVersion or 0) + 1
end

-- What happens to your auctions: { name, fn(w, n) } each, its trigger ("Your auctions") after it
local AUCTIONS = {
    { "post", function(w, n)
        local key = ({ M.BELT, M.VEST, M.CURED })[n % 3 + 1]
        n = math.min(n, w.bags[tonumber(key)] or 0)
        if n < 1 then return end
        local r, commodity = w.FM.R(), key == M.CURED
        w.aid = (w.aid or 0) + 1
        r.posts[#r.posts + 1] = table.concat({ B(Minute(w)), "Tester", key, B(n), B(3000), "2", commodity and "c" or "i",
            commodity and "a" .. w.aid or "" }, ",")
        w.FM.postsVersion = (w.FM.postsVersion or 0) + 1
        w.FM.listingsVersion = (w.FM.listingsVersion or 0) + 1
        for i = 1, commodity and 1 or n do
            w.auctions[#w.auctions + 1] = { aid = commodity and "a" .. w.aid or "a" .. w.aid .. "x" .. i, key = key, n = commodity and n or 1,
                buyout = 3000 * (commodity and n or 1) }
        end
        W.Loot(w, key, -n)
        w.FM.DataMoved("post")
    end },
    { "look at the auctions", function(w) Look(w) w.FM.DataMoved("post") end },
    { "sale", function(w)
        local a = table.remove(w.auctions, 1)
        if not a then return end
        Event(w, "osold", a)
        local r = w.FM.R()
        r.invoices[#r.invoices + 1] = table.concat({ B(Minute(w)), "Tester", "seller", "Item " .. a.key, "Buyer", B(a.n), B(a.buyout),
            B(a.buyout), "a", "5", B(Minute(w)) }, ",")
        Look(w)
        w.FM.DataMoved("sale")
    end },
    { "cancel", function(w)
        local a = table.remove(w.auctions)
        if not a then return end
        Event(w, "ocancel", a)
        w.coming[#w.coming + 1] = { id = tonumber(a.key), n = a.n }
        w.FM.DataMoved("cancel")
    end },
    { "a post written again", function(w, n) -- (its units, as the AH's answer tells them)
        local posts = w.FM.R().posts
        local f = w.FM.Split(posts[1] or "", ",")
        if not f[4] then return end
        f[4] = B(n)
        posts[1] = table.concat(f, ",")
        w.FM.postsVersion = (w.FM.postsVersion or 0) + 1
        w.FM.DataMoved("post")
    end },
    { "a filter", function(w, n)
        local s = w.FM.GetSettings()
        if n % 2 == 0 then s.tableProfitPct = 5 + n % 7 else s.tableListedShare8On = not s.tableListedShare8On end
        w.FM.RequestPass("inputs")
    end },
}

-- What you do beside a plan (W.ASIDE), and you go elsewhere: the vendor a step names is the one nearest to you
local ASIDE = { { "a way to another town", function(w) w.town = (w.town or 0) + 1 end } }
for _, aside in ipairs(W.ASIDE) do ASIDE[#ASIDE + 1] = aside end

-- The plan with everything of it as text
local function Plan(w)
    local FM, out = w.FM, {}
    for _, field in ipairs(FM.PICK_FIELDS) do
        if field ~= "pickRows" then out[field] = FM.trade[field] end
    end
    return M.Text({ PICK_FIELDS = FM.PICK_FIELDS }, out) .. "\nat " .. tostring(FM.trade.pickAt)
end

-- The first line that differs, for the message
local function Differ(a, b)
    if a == b then return nil end
    local i = 1
    while a:sub(i, i) == b:sub(i, i) do i = i + 1 end
    return "kept: ..." .. a:sub(math.max(1, i - 200), i + 160) .. "\n  made: ..." .. b:sub(math.max(1, i - 200), i + 160)
end

local MARKETS = {
    { seed = 1 }, { seed = 4, bags = { [M.HAT] = 20 } }, { seed = 5, auctions = true }, { seed = 7, auctions = true, picks = 5 },
    { seed = 8, auctions = true, bags = { [M.BELT] = 30, [M.VEST] = 12, [M.CURED] = 40 },
        yours = function(FM) FM.SetPickAmount(M.VEST, 20) FM.FreezePick(M.BELT) end },
    { seed = 9, all = true, bags = { [M.BELT] = 6 } },
}

local judged = { 0, 0 } -- in all markets: with the kept pieces, without

for _, market in ipairs(MARKETS) do
    H.test("kept pieces: every plan is what one that makes them all gives, market " .. market.seed, function()
        local worlds = {}
        for i = 1, 2 do
            local w = W.Load(nil, market.bags)
            local FM = w.FM
            if i == 2 then Forget(FM) end
            w.auctions = {}
            local AtVendor = FM.AtVendor
            FM.AtVendor = function(...) return AtVendor(...) .. " in town " .. (w.town or 0) end
            local s = FM.GetSettings()
            s.tableAutoAuctions = market.auctions or false
            s.tableAutoInputs = true
            if market.all then FM.TableFilters("picks").allStock = true end
            if market.picks then s.tablePicksDynamic, s.tableInvestPicks = false, market.picks end
            FM.RequestPass("refresh")
            W.Settle(w)
            if market.yours then market.yours(FM) W.Settle(w) end
            worlds[i] = w
        end
        local kept, made = worlds[1], worlds[2]
        H.eq(Differ(Plan(kept), Plan(made)), nil, "the first plan")
        local next, evals, light = W.Random(market.seed), { 0, 0 }, 0
        for i = 1, 24 do
            local auction = i % 3 == 0 and AUCTIONS[next(#AUCTIONS)] or nil
            local event, n, wait = not auction and W.Event(next) or nil, next(40), ({ 0, 1, 30, 60, 600, 3600, 5 * 3600 })[next(7)]
            local aside = i % 4 == 0 and ASIDE[next(#ASIDE)] or nil
            local what = string.format("event %d (%s%s, %d s after the one before)", i, (event or auction)[1], aside and " after " .. aside[1] or "", wait)
            for k, w in ipairs(worlds) do
                w.env.clock = w.env.clock + wait
                if aside then aside[2](w) end
                if event then event[2](w) else auction[2](w, n) end
                W.Settle(w)
                local pass = W.LastPass(w)
                evals[k] = evals[k] + (pass.record.count.evals or 0)
                if k == 1 and pass.flags:find("l", 1, true) then light = light + 1 end
            end
            H.eq(Differ(Plan(kept), Plan(made)), nil, what)
        end
        H.eq(light >= 6, true, "light passes: " .. light)
        H.eq(evals[1] <= evals[2], true, "never more judged: " .. evals[1] .. " of " .. evals[2])
        judged[1], judged[2] = judged[1] + evals[1], judged[2] + evals[2]
    end)
end

-- One place for a new craft (Crafting diversity 1): the belts take leather from your bags, and what they leave decides whether
-- the cured leather comes in as a craft of what you hold. No pick while too little is left, it is one once more arrives
-- (review round 1 of PR 316: a material the belts had taken from was not noted, so the old "no pick" came back)
for _, scene in ipairs({ { picks = 2, leather = 87 }, { picks = 3, leather = 87 }, { picks = 2, leather = 54 }, { picks = 1, leather = 60 } }) do
    H.test(string.format("kept pieces: what the plan's picks leave of a material, %d picks, %d leather", scene.picks, scene.leather), function()
        local worlds, new = {}, 0
        for i = 1, 2 do
            local w = W.Load(nil, { [M.LEATHER] = scene.leather })
            if i == 2 then Forget(w.FM) end
            local s = w.FM.GetSettings()
            s.tablePicksDynamic, s.tableInvestPicks = false, scene.picks
            s.craftDiversity, w.FM.TableFilters("picks").craftDiversity = 1, 1
            w.FM.RequestPass("refresh")
            W.Settle(w)
            worlds[i] = w
        end
        for i, n in ipairs({ 1, 2, 30, 3, 60 }) do
            for _, w in ipairs(worlds) do W.Loot(w, M.LEATHER, n) end
            H.eq(Differ(Plan(worlds[1]), Plan(worlds[2])), nil, "loot " .. i .. ", " .. n .. " leather")
            H.eq(W.LastPass(worlds[1]).flags, W.LastPass(worlds[2]).flags, "loot " .. i .. ": held or a new plan")
            if W.LastPass(worlds[1]).flags:find("p", 1, true) then new = new + 1 end
        end
        if scene.picks > 1 then H.eq(new >= 1, true, "a new plan once enough is left") end
    end)
end

H.test("kept pieces: fewer candidates are judged with them", function()
    H.eq(judged[1] < judged[2], true, judged[1] .. " of " .. judged[2])
end)

H.test("kept pieces: a light pass that touches no auction of yours reads no auction log and makes no candidate but its items'", function()
    local w = W.Load(nil, { [M.BELT] = 6 })
    local FM = w.FM
    w.auctions = {}
    AUCTIONS[1][2](w, 3) -- (3 belts posted, and what the AH says of them)
    AUCTIONS[2][2](w)
    W.Settle(w)
    FM.RequestPass("refresh")
    W.Settle(w)
    W.Loot(w, M.LEATHER, 1)
    local r, read, made = FM.R(), {}, {}
    local lists = { [r.posts] = "posts", [r.ahEvents or r.posts] = r.ahEvents and "events" or "posts", [r.invoices] = "sales" }
    local ReadLog, Candidate = FM.ReadLog, FM.PicksCandidate
    FM.ReadLog = function(list, ...)
        read[#read + 1] = lists[list] or "a list"
        return ReadLog(list, ...)
    end
    FM.PicksCandidate = function(out, base, make)
        return Candidate(out, base, function(...)
            made[#made + 1] = base.key
            return make(...)
        end)
    end
    local function Uses(key, item)
        for _, row in ipairs(FM.trade.crafts) do
            for _, g in ipairs(row.key == key and row.craft.reagents or {}) do
                if g.key == item then return true end
            end
        end
        return key == item
    end
    for _, event in ipairs({ { M.LEATHER, 2 }, { M.CLOTH, 3 }, { M.LEATHER, -1 } }) do
        read, made = {}, {}
        W.Loot(w, event[1], event[2])
        H.eq(W.LastPass(w).flags:find("l", 1, true) ~= nil, true, "(a light pass)")
        H.eq(table.concat(read, " "), "", event[2] .. " of " .. event[1] .. ": no log is read")
        for _, key in ipairs(made) do
            H.eq(Uses(key, event[1]), true, event[2] .. " of " .. event[1] .. ": a candidate of " .. key .. " made again")
        end
        H.eq(#made, W.LastPass(w).record.count.cands or 0, "/ffm perf counts them")
    end
    read, made = {}, {}
    w.gold = w.gold - 100
    w.env.FireEvent("PLAYER_MONEY")
    W.Settle(w)
    H.same({ W.LastPass(w).flags:find("l", 1, true) ~= nil, #read, #made }, { true, 0, 0 }, "gold alone: neither")
    -- a post of yours: its log is read again
    AUCTIONS[1][2](w, 3)
    W.Loot(w, M.LEATHER, 1)
    H.eq(#read > 0, true, "after a post they are")
end)
